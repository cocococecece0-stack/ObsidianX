// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <math.h>
#include <string.h>

static inline int OXRenderPercent(uint64_t memoryMiB,int configured,bool manual) {
    if (!manual && configured==100 && memoryMiB>0 && memoryMiB<=4096) return 75;
    return configured;
}
static inline bool OXSafeDraw(const char *model) {
    return model && (!strcmp(model,"iPhone12,1") ||
        !strcmp(model,"iPhone12,3") || !strcmp(model,"iPhone12,5") || !strcmp(model,"iPhone12,8"));
}

static inline bool OXApplyLight(bool requested, bool customGraphics) { return requested && !customGraphics; }

typedef struct { int cpus, chunkWorkers, coverPixels, reserveMiB, maxHeapMiB; } OXResources;
static inline OXResources OXPlan(uint64_t ramMiB, int logical, int heat) {
    OXResources r;
    if (ramMiB <= 3200) r=(OXResources){2,1,864,512,768};
    else if (ramMiB <= 4608) r=(OXResources){3,1,1152,640,1024};
    else if (ramMiB <= 6656) r=(OXResources){4,2,1536,896,1536};
    else r=(OXResources){5,3,1920,1024,2560};
    if (heat>=2) { r.cpus=2; r.chunkWorkers=1; r.coverPixels=864; }
    if (logical>0 && logical<r.cpus) r.cpus=logical;
    if (r.chunkWorkers>=r.cpus) r.chunkWorkers=r.cpus>1?r.cpus-1:1;
    return r;
}
// os_proc_available_memory is additional process headroom. Zero is unknown.
static inline int OXAutoHeap(OXResources plan, int requested, uint64_t availableMiB) {
    if (requested<=0) return requested;
    int upper=requested<plan.maxHeapMiB?requested:plan.maxHeapMiB;
    if (!availableMiB) return upper;
    int64_t room=(int64_t)availableMiB-plan.reserveMiB;
    if (room<512) return 0;
    return room<upper ? (int)(room/16)*16 : upper;
}

static inline int OXProfileHeap(OXResources plan,int requested,uint64_t available,int power) {
    return OXAutoHeap(plan,power == 2 ? plan.maxHeapMiB : requested,available);
}
static inline int OXDefaultFPS(int power, int requested, uint64_t memoryMiB) {
    int ceiling = power==1 ? 45 : power==0 || memoryMiB<=4096 ? 60 : 120;
    return requested>=10 && requested<ceiling ? requested : ceiling;
}
static inline int OXFrameLimit(int target,int heat,int cap) {
    return heat>=2 && (cap==30 || cap==45) && cap<target ? cap : target;
}

typedef struct { double x,y,w,h; } OXRect;
enum { OXMark,OXControlsNav,OXModsNav,OXReportNav,OXPrefsNav,OXBuild,OXPlayer,
       OXCaption,OXBrand,OXDetails,OXVersion,OXPlay,OXStats,OXNodeCount };
typedef struct { OXRect nodes[OXNodeCount]; } OXScene;
static inline OXScene OXCompose(double w,double h,bool compact) {
    OXScene s={0};
    double left=fmin(210,w*.224), right=fmin(compact?316:270,w*(compact?.307:.263));
    double x=left+10, width=w-right-x-12;
    double rail=fmin(48,(h-66)/5), top=(h-rail*5)/2+22;
    double banner=h*.39, action=h*.165, rx=w-right;
    s.nodes[OXMark]=(OXRect){13,top-41,31,31};
    s.nodes[OXBuild]=(OXRect){50,top-41,left-55,31};
    s.nodes[OXPlayer]=(OXRect){7,top,left-14,rail-3};
    for(int i=0;i<4;i++) s.nodes[OXControlsNav+i]=(OXRect){7,top+(i+1)*rail,left-14,rail-2};
    s.nodes[OXCaption]=(OXRect){x+13,12+banner-27,width-22,18};
    s.nodes[OXBrand]=(OXRect){x+12,12+banner-64,width-20,36};
    s.nodes[OXDetails]=(OXRect){rx+8,50,right-22,41};
    s.nodes[OXVersion]=(OXRect){x,banner+16,width,44};
    s.nodes[OXPlay]=(OXRect){x,banner+66,width,action};
    s.nodes[OXStats]=(OXRect){rx+6,93,right-19,36};
    return s;
}

// Suppress sustained overproduction only. No catch-up debt after a slow frame.
typedef struct { double previous; unsigned fast; } OXPacer;
static inline double OXExcessDelay(OXPacer *p,double now,int hz) {
    double elapsed=now-p->previous;
    p->previous=now;
    if (hz<60 || elapsed<=0 || elapsed>=1.05/hz) { p->fast=0; return 0; }
    double interval=1.0/hz;
    if (p->fast<4) {
        if (elapsed<.9*interval) p->fast++; else p->fast=0;
    }
    return p->fast>=4 && interval-elapsed>.0004 ? interval-elapsed:0;
}
