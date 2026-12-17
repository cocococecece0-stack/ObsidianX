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
    // Use a monotonic deadline for render waits, sampling input every 3 ms or sooner.
    if (seconds <= 0.010) {
        static _Thread_local mach_timebase_info_data_t base;
        static _Thread_local double late;
        if (!base.denom) mach_timebase_info(&base);
        const double ticks = 1e9 * base.denom / base.numer;
        const double step = fmin(seconds, 0.003);
        const double delay = step - fmin(step * .45, late);
        uint64_t begin = mach_absolute_time();
        uint64_t until = begin + (uint64_t)(delay*ticks);
        mach_wait_until(until);
        uint64_t actual = mach_absolute_time();
        atomic_fetch_add_explicit(&oxWaitCalls,1,memory_order_relaxed);
        atomic_fetch_add_explicit(&oxWaitTicks,actual-begin,memory_order_relaxed);
        double error = actual > until ? (actual-until)/ticks : 0;
        late = .8 * late + .2 * fmin(error, 0.001);
        return;
    }
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    // Bound long waits so controller events without a callback can still be serviced.
    long ns = (long)(fmin(seconds, 0.05) * 1e9);
    deadline.tv_nsec += ns;
    if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000L; }
    pthread_mutex_lock(&oxWaitMutex);
    while (!atomic_exchange_explicit(&oxPending,false,memory_order_acquire)) {
        uint64_t begin = mach_absolute_time();
        int result = pthread_cond_timedwait(&oxCondition,&oxWaitMutex,&deadline);
        atomic_fetch_add_explicit(&oxWaitTicks,mach_absolute_time()-begin,memory_order_relaxed);
        atomic_fetch_add_explicit(&oxWaitCalls,1,memory_order_relaxed);
        if (result != 0) break;
    }
    pthread_mutex_unlock(&oxWaitMutex);
}
