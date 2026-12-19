// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#import "OXPolicy.h"
#import "OXEngine.h"
#import <mach/mach.h>
#import <string.h>

// 0 selects the automatic phone policy, 1 leaves the JVM unmodified.
// Explicit processor counts from the previous build remain valid.
static inline int OXProcessorBudget(NSInteger setting, uint64_t bytes, NSInteger logical) {
    if (setting == 1 || logical < 2) return 0;
    if (setting >= 2 && setting <= 4) return (int)MIN(setting,logical);
    return bytes ? OXPlan(bytes>>20,(int)logical,0).cpus : 0;
}
static inline int OXBudget(void) {
    NSProcessInfo *p = NSProcessInfo.processInfo;
    if (OXInt(@"ox.power",0)==1) return MIN(2,(int)p.processorCount);
    NSInteger mode=OXInt(@"ox.workers",0);
    if (!mode && p.thermalState>=NSProcessInfoThermalStateSerious) return MIN(2,(int)p.processorCount);
    return OXProcessorBudget(mode,p.physicalMemory,p.processorCount);
}
// Keep a core available for the integrated server. The common pool may still
// use two workers, but the chunk pool can be constrained independently.
static inline int OXChunkBudget(int budget) {
    if (budget<2) return 0;
    if (OXInt(@"ox.power",0)==1) return 1;
    NSInteger setting=OXInt(@"ox.background",0);
    if (setting==0) {
        NSProcessInfo *p = NSProcessInfo.processInfo;
        return MIN(budget-1,OXPlan(p.physicalMemory>>20,(int)p.processorCount,(int)p.thermalState).chunkWorkers);
    }
    return (int)MIN(budget-1,MAX(1,setting));
}
static inline NSArray<NSString *> *OXWorkerArguments(int budget, NSString *custom) {
    if (budget < 2 || budget > 5 || [custom containsString:@"-XX:ActiveProcessorCount="]) return @[];
    NSMutableArray *result = [NSMutableArray array];
    NSDictionary *settings = @{@"-XX:ActiveProcessorCount=":@(budget),
        @"-Dmax.bg.threads=":@(OXChunkBudget(budget)),
        @"-Djava.util.concurrent.ForkJoinPool.common.parallelism=":@(budget-1)};
    for (NSString *key in [settings.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (![custom containsString:key]) [result addObject:[key stringByAppendingString:[settings[key] stringValue]]];
    }
    return result;
}

// Classify names locally. Never write thread names or Mach identifiers to the log.
static inline int OXThreadGroup(const char *n) {
    if (strstr(n,"Render thread") || strstr(n,"Client thread")) return 0;
    if (strstr(n,"Server thread")) return 1;
    if (strstr(n,"CompilerThread") || strstr(n,"CompilerThre") || strstr(n,"JIT Compiler")) return 2;
    if (strstr(n,"GC Thread") || strstr(n,"G1 ") || strstr(n,"GC task")) return 3;
    if (strstr(n,"ForkJoin") || strstr(n,"Worker-") || strstr(n,"Chunk") || strstr(n,"worker-")) return 4;
    return 5;
}
static inline NSString *OXThreadSample(void) {
    thread_act_array_t threads = NULL;
    mach_msg_type_number_t count = 0;
    mach_port_t task = mach_task_self();
    if (task_threads(task, &threads, &count) != KERN_SUCCESS) return @",-1,-1,-1,-1,-1,-1";
    double groups[6] = {0};
    unsigned read = 0;
    for (mach_msg_type_number_t i=0;i<count;i++) {
        thread_extended_info_data_t stat = {0};
        mach_msg_type_number_t size = THREAD_EXTENDED_INFO_COUNT;
        if (thread_info(threads[i],THREAD_EXTENDED_INFO,(thread_info_t)&stat,&size)==KERN_SUCCESS) {
            stat.pth_name[sizeof(stat.pth_name)-1] = 0;
            groups[OXThreadGroup(stat.pth_name)] += 100.0 * stat.pth_cpu_usage / TH_USAGE_SCALE;
            read++;
        }
        mach_port_deallocate(task,threads[i]);
    }
    if (threads) vm_deallocate(task,(vm_address_t)threads,count*sizeof(*threads));
    if (!read) return @",-1,-1,-1,-1,-1,-1";
    return [NSString stringWithFormat:@",%.1f,%.1f,%.1f,%.1f,%.1f,%.1f",
        groups[0],groups[1],groups[2],groups[3],groups[4],groups[5]];
}
