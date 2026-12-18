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
    const double side=fmin(56,fmax(44,(h-48)/5));
    const double x=12+side+fmax(22,w*.047), right=w-14;
    const double width=fmin(420,w*(compact?.34:.405));
    const double y=fmin(h-226,fmax(54,(h-226)*.52));
    const double player=fmin(186,w*.27);
    s.nodes[OXMark]=(OXRect){15,13,side-6,side-6};
    for(int i=0;i<4;i++) s.nodes[OXControlsNav+i]=(OXRect){12,h-10-(4-i)*side-(3-i)*6,side,side};
    s.nodes[OXBuild]=(OXRect){x,15,width,28};
    s.nodes[OXPlayer]=(OXRect){right-player,8,player,44};
    s.nodes[OXCaption]=(OXRect){x,y,width,17};
    s.nodes[OXBrand]=(OXRect){x-2,y+15,width+16,60};
    s.nodes[OXDetails]=(OXRect){x,y+79,width,19};
    s.nodes[OXVersion]=(OXRect){x,y+112,width,44};
    s.nodes[OXPlay]=(OXRect){x,y+166,width,fmin(60,h*.16)};
    s.nodes[OXStats]=(OXRect){right-186,h-47,186,36};
    return s;
}
