// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <time.h>
#include <math.h>
#include <mach/mach_time.h>
#include <mach/mach.h>

// Single GLFW event consumer. Coalesce bursts of key/cursor events.
static pthread_mutex_t oxWaitMutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t oxCondition = PTHREAD_COND_INITIALIZER;
static atomic_bool oxPending;
static atomic_uint oxWaitCalls;
static _Atomic(uint64_t) oxWaitTicks;
static double OXConsumeWaitMS(unsigned *calls) {
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    *calls = atomic_exchange_explicit(&oxWaitCalls,0,memory_order_relaxed);
    return (double)atomic_exchange_explicit(&oxWaitTicks,0,memory_order_relaxed) * base.numer / base.denom / 1e6;
}

static void OXWake(void) {
    if (atomic_exchange_explicit(&oxPending,true,memory_order_release)) return;
    pthread_mutex_lock(&oxWaitMutex);
    pthread_cond_signal(&oxCondition);
    pthread_mutex_unlock(&oxWaitMutex);
}

static void OXWait(double seconds) {
    if (!isfinite(seconds) || seconds <= 0) return;
    if (atomic_exchange_explicit(&oxPending,false,memory_order_acquire)) return;
    // Apple relative waits use a monotonic clock. Let touch input interrupt
    // short frame waits too, instead of waking the JVM every 3 ms.
    const long ns=(long)(fmin(seconds,0.05)*1e9);
    if (ns<=0) return;
    struct timespec delay={0,ns};
    pthread_mutex_lock(&oxWaitMutex);
    if (!atomic_exchange_explicit(&oxPending,false,memory_order_acquire)) {
        uint64_t begin = mach_absolute_time();
        pthread_cond_timedwait_relative_np(&oxCondition,&oxWaitMutex,&delay);
        atomic_exchange_explicit(&oxPending,false,memory_order_acquire);
        atomic_fetch_add_explicit(&oxWaitTicks,mach_absolute_time()-begin,memory_order_relaxed);
        atomic_fetch_add_explicit(&oxWaitCalls,1,memory_order_relaxed);
    }
    pthread_mutex_unlock(&oxWaitMutex);
}
