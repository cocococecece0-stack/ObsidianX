// SPDX-License-Identifier: GPL-3.0-only
#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <math.h>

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

typedef struct { double x,y,w,h; } OXRect;
enum { OXMark,OXControlsNav,OXModsNav,OXReportNav,OXPrefsNav,OXBuild,OXPlayer,
       OXCaption,OXBrand,OXDetails,OXVersion,OXPlay,OXStats,OXNodeCount };
typedef struct { OXRect nodes[OXNodeCount]; } OXScene;
static inline OXScene OXCompose(double w,double h,bool compact) {
    OXScene s={0};
    double x=fmin(50,w*.052), right=w-x;
    double player=fmin(155,w*.21), navWidth=fmin(475,w-2*x-60-player);
    double navHeight=fmin(52,fmax(44,h*.13));
    double width=fmin(395,w*(compact?.39:.475));
    double playHeight=fmin(60,h*.15);
    double actionY=h-playHeight-fmin(36,h*.075);
    double titleY=navHeight+9+fmax(0,(actionY-navHeight-9-150)*.5);
    s.nodes[OXMark]=(OXRect){x,10,36,36};
    for(int i=0;i<4;i++) s.nodes[OXControlsNav+i]=(OXRect){x+46+i*navWidth/4,6,navWidth/4,navHeight};
    s.nodes[OXPlayer]=(OXRect){right-player,7,player,44};
    s.nodes[OXCaption]=(OXRect){x,titleY,width,16};
    s.nodes[OXBrand]=(OXRect){x-3,titleY+14,width+16,61};
    s.nodes[OXDetails]=(OXRect){x,titleY+77,width,18};
    s.nodes[OXVersion]=(OXRect){x,actionY-49,width,44};
    s.nodes[OXPlay]=(OXRect){x,actionY,width,playHeight};
    s.nodes[OXBuild]=(OXRect){right-172,actionY-6,172,22};
    s.nodes[OXStats]=(OXRect){right-178,actionY+17,178,30};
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
