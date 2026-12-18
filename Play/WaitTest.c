#include "OXWait.h"
#include <stdio.h>
#include <assert.h>
#include <unistd.h>
static double now(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return t.tv_sec + 1e-9*t.tv_nsec;
}
static void *notify(void *unused) { usleep(3000); OXWake(); return NULL; }
int main(void) {
    double cpu[2], elapsed[2];
    for (int run=0; run<2; run++) {
        double start=now();
        clock_t a=clock();
        for (int n=0;n<120;n++) {
            double until=now()+.005;
            double remaining;
            while ((remaining=until-now())>0) if (run) OXWait(remaining);
        }
        cpu[run]=(double)(clock()-a)/CLOCKS_PER_SEC;
        elapsed[run]=now()-start;
        printf("WAIT_TEST %d wall=%.4f CPU=%.4f\n",run,elapsed[run],cpu[run]);
    }
    assert(elapsed[1] >= .59 && cpu[1] < cpu[0]);
    unsigned calls = 0;
    assert(OXConsumeWaitMS(&calls)>450 && calls>=120);
    assert(OXConsumeWaitMS(&calls)==0 && calls==0);
    pthread_t producer;
    assert(!pthread_create(&producer,NULL,notify,NULL));
    OXWait(.05);
    pthread_join(producer,NULL);
    assert(!atomic_load(&oxPending));
    assert(!pthread_create(&producer,NULL,notify,NULL));
    OXWait(.010);
    pthread_join(producer,NULL);
    // Scheduler preemption may deliver the event after the timeout.
    OXWait(.0001);
    OXWake(); OXWake(); OXWait(.01);
    assert(!atomic_load(&oxPending));
}
