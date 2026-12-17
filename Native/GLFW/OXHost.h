#pragma once
#include <stdint.h>
typedef struct {
    void *owner;
    void *(*context)(void *);
    int (*current)(void *, int);
    int (*swap)(void *);
    int (*closing)(void *);
    int (*event)(void *, int *, int *, double *, double *);
    void (*grab)(void *, int);
    void (*hint)(void *, int, int);
} OXHost;
