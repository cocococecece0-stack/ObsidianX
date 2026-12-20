// SPDX-License-Identifier: GPL-3.0-only
#import "OXSettings.h"
#import "OXDiagnostic.h"
#import "OXTheme.h"
#import "OXStudio.h"
#import "LauncherPreferences.h"

// Only keys and numeric choices declared in these sections may cross the bridge.
NSDictionary *OXPreferences(NSDictionary *request) {
    NSArray *pages = @[
        @[OXText(@"Session"),@"play.circle.fill",@[
            @[@"ox.cacheOnly",OXText(@"Cache only")],@[@"ox.wifi",OXText(@"Wi-Fi downloads")],
            @[@"ox.guardSwipe",OXText(@"Guard bottom swipe")],@[@"ox.moveHUD",OXText(@"Drag FPS overlay")],@[@"ox.fullHUD",OXText(@"Expanded overlay")],@[@"ox.opacity",OXText(@"Overlay background"),@[@35,@55,@75,@95]],
            @[@"ox.jank",OXText(@"Peak frame time")],@[@"ox.cpu",OXText(@"Overlay CPU usage")],@[@"ox.trace",OXText(@"Record CSV samples")],@[@"resetHUD",OXText(@"Reset overlay position")]]],
        @[OXText(@"System"),@"cpu",@[
            @[@"cool",OXText(@"Reduce background load")],@[@"!ox.unpaced",OXText(@"Display sync")],
            @[@"ox.workers",OXText(@"Java parallelism"),@[@0,@1,@2,@3,@4],@[OXText(@"Auto by memory"),OXText(@"JVM default"),@"2 CPU",@"3 CPU",@"4 CPU"]],@[@"ox.background",OXText(@"Chunk threads · 0 auto"),@[@0,@1,@2,@3]],@[@"!ox.legacyWait",OXText(@"GLFW event wait")],@[@"!ox.noStats",OXText(@"Sample CPU threads")],@[@"video.resolution",OXText(@"Resolution, %"),@[@50,@65,@75,@85,@100,@125,@150]],
            @[@"ox.light",OXText(@"Light graphics (optional)")],
            @[@"ox.chunks",OXText(@"Render distance in chunks"),@[@2,@3,@4,@5,@6,@8]],@[@"ox.blend",OXText(@"Biome blending"),@[@0,@1,@2,@3,@5]],@[@"ox.entities",OXText(@"Entity distance, %"),@[@50,@75,@100]],@[@"ox.ao",OXText(@"Smooth lighting")],
            @[@"video.silence_other_audio",OXText(@"Stop music")],@[@"video.performance_hud",OXText(@"Metal diagnostics")]]],
        @[OXText(@"Controls"),@"gamecontroller.fill",@[
            @[@"studio",OXText(@"Button layout")],@[@"touch",OXText(@"Control profile")],
            @[@"control.button_scale",OXText(@"Button size"),@[@65,@80,@90,@100,@110,@125,@150,@175,@200]],
            @[@"control.mouse_speed",OXText(@"Cursor speed"),@[@50,@75,@90,@100,@125,@150,@200]],
            @[@"control.press_duration",OXText(@"Long press, ms"),@[@180,@240,@320,@400,@500,@650]],
            @[@"!control.disable_haptics",OXText(@"Haptics")],@[@"control.virtmouse_enable",OXText(@"Virtual mouse")],
            @[@"control.gesture_mouse",OXText(@"Mouse gestures")],@[@"control.gesture_hotbar",OXText(@"Hotbar gestures")],
            @[@"control.slideable_hotbar",OXText(@"Swipe to select item")],@[@"control.gyroscope_enable",OXText(@"Gyroscope")],
            @[@"control.gyroscope_sensitivity",OXText(@"Gyroscope, %"),@[@25,@50,@75,@100,@125,@150,@200]],
            @[@"control.gyroscope_invert_x_axis",OXText(@"Invert X axis")],@[@"control.hardware_hide",OXText(@"Hide controls with gamepad")]]],
        @[OXText(@"Covers"),@"photo.stack",@[
            @[@"ox.black",OXText(@"OLED black")],@[@"ox.mountains",OXText(@"Mountains")],
            @[@"ox.compact",OXText(@"Compact launch")],@[@"ox.island",OXText(@"Islands")],@[@"ox.eclipse",OXText(@"Eclipse")],@[@"ox.sunset",OXText(@"Sunset")],@[@"!ox.hideStats",OXText(@"Memory and heat on Home")]]],
        @[OXText(@"About"),@"info.circle.fill",@[
            @[@"author",@"vadimkapipirka"],@[@"repo",OXText(@"Source and feedback")],
            @[@"info",OXBuildLabel()],@[@"license",OXText(@"Engine and license")]]]
    ];

    NSString *selected=request[@"key"];
    NSNumber *value=request[@"value"];
    if ([selected isEqual:@"cool"]) {
        OXSet(@"ox.workers",0); OXSet(@"ox.background",0); OXSet(@"ox.noStats",1);
        OXSet(@"ox.legacyWait",0); OXSet(@"ox.unpaced",0); OXSet(@"ox.trace",0);
        setPrefBool(@"general.debug_logging",NO); setPrefBool(@"video.performance_hud",NO);
        setPrefBool(@"java.auto_ram",YES);
    } else if ([selected isEqual:@"resetHUD"]) {
        for (NSString *k in @[@"ox.hudX",@"ox.hudY"]) [NSUserDefaults.standardUserDefaults removeObjectForKey:k];
    }
    NSArray *covers=@[@"ox.island",@"ox.mountains",@"ox.eclipse",@"ox.sunset"];
    NSDictionary *defaults=@{@"ox.opacity":@75,@"ox.chunks":@4,@"ox.entities":@75,@"ox.noStats":@1};
    NSMutableDictionary *values=[NSMutableDictionary dictionary];
    for (NSArray *page in pages) for (NSArray *row in page[2]) {
        NSString *name=row[0];
        if (![name containsString:@"."]) continue;
        BOOL invert=[name hasPrefix:@"!"];
        NSString *key=invert ? [name substringFromIndex:1] : name;
        BOOL local=[key hasPrefix:@"ox."];
        BOOL scale=[key isEqual:@"video.resolution"];
        if ([selected isEqual:name] && [value isKindOfClass:NSNumber.class]) {
            if (row.count>2) {
                if ([row[2] containsObject:value]) {
                    if (scale) OXSet(@"ox.manualScale",1);
                    if (local) OXSet(key,value.integerValue); else setPrefFloat(key,value.floatValue);
                }
            } else {
                BOOL on=invert ? !value.boolValue : value.boolValue;
                if (local) OXSet(key,on); else setPrefBool(key,on);
                if ([key isEqual:@"ox.cacheOnly"] || [key isEqual:@"ox.wifi"])
                    [NSNotificationCenter.defaultCenter postNotificationName:@"OXNetworkChanged" object:nil];
                if (on && [covers containsObject:key]) for (NSString *other in covers) {
                    if (![other isEqual:key]) { OXSet(other,0); values[other]=@0; }
                }
            }
        }
        NSInteger n=local ? OXInt(key,[defaults[key] integerValue]) :
            (row.count>2 ? [getPrefObject(key) integerValue] : getPrefBool(key));
        if (scale) n=OXRenderScale((int)n);
        values[name]=@(invert ? !n : n);
    }
    return @{@"pages":pages,@"values":values};
}
