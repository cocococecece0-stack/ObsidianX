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
    const double x=fmin(48,w*.044), right=w-x;
    const double dock=fmin(58,fmax(44,h*.147));
    const double dockY=h-dock-8;
    const double span=fmin(w-2*x,900), stride=(span+8)/4;
    const double height=fmin(62,fmax(44,h*.155));
    const double actionY=dockY-height-fmin(34,h*.052);
    const double titleY=(actionY-99+49)*.5;
    const double width=fmin(460,w*(compact?.445:.55));
    const double playWidth=width*.405;
    s.nodes[OXMark]=(OXRect){x,7,38,38};
    for(int i=0;i<4;i++) s.nodes[OXControlsNav+i]=(OXRect){(w-span)/2+i*stride,dockY,stride-8,dock};
    const double buildWidth=fmin(126,w*.18);
    s.nodes[OXBuild]=(OXRect){x+48,12,buildWidth,28};
    s.nodes[OXPlayer]=(OXRect){right-162,5,162,44};
    s.nodes[OXCaption]=(OXRect){x,titleY,width,17};
    s.nodes[OXBrand]=(OXRect){x-2,titleY+15,width+10,62};
    s.nodes[OXDetails]=(OXRect){x,titleY+80,width,19};
    s.nodes[OXVersion]=(OXRect){x,actionY,width-playWidth-8,height};
    s.nodes[OXPlay]=(OXRect){x+width-playWidth,actionY,playWidth,height};
    const double statsWidth=fmin(182,right-172-(x+48+buildWidth+8));
    s.nodes[OXStats]=(OXRect){right-172-statsWidth,10,statsWidth,34};
    return s;
}
