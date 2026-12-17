// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <time.h>
#include <math.h>
#include <errno.h>

// Single GLFW event consumer. Coalesce bursts of key/cursor events.
static pthread_mutex_t oxWaitMutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t oxCondition = PTHREAD_COND_INITIALIZER;
static atomic_bool oxPending;

static void OXWake(void) {
    if (atomic_exchange_explicit(&oxPending,true,memory_order_release)) return;
    pthread_mutex_lock(&oxWaitMutex);
    pthread_cond_signal(&oxCondition);
    pthread_mutex_unlock(&oxWaitMutex);
}

static void OXWait(double seconds) {
    if (!isfinite(seconds) || seconds <= 0) return;
    struct timespec deadline;
    clock_gettime(CLOCK_REALTIME, &deadline);
    // Bound long waits so controller events without a callback can still be serviced.
    long ns = (long)(fmin(seconds, 0.05) * 1e9);
    deadline.tv_nsec += ns;
    if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000L; }
    pthread_mutex_lock(&oxWaitMutex);
    while (!atomic_exchange_explicit(&oxPending,false,memory_order_acquire)) {
        if (pthread_cond_timedwait(&oxCondition,&oxWaitMutex,&deadline) != 0) break;
    }
    pthread_mutex_unlock(&oxWaitMutex);
}
