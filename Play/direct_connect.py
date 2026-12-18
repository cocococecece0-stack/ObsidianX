"""Attach an optional address to one download task, never to a saved profile."""


def integrate_direct_connect(edit):
    nav = "Natives/LauncherNavigationController.m"
    edit("Natives/MinecraftResourceDownloadTask.h", "@property NSMutableDictionary* metadata;",
         "@property NSMutableDictionary* metadata;\n@property(nonatomic, copy) NSString *oxServer;")
    edit(nav, "- (void)launchMinecraft:(UIButton *)sender {", """- (void)launchMinecraft:(UIButton *)sender {
    [self oxLaunchServer:nil];
}

- (void)oxLaunchServer:(NSString *)address {""")
    edit(nav, "    self.task = [MinecraftResourceDownloadTask new];\n    dispatch_async",
         "    self.task = [MinecraftResourceDownloadTask new];\n    self.task.oxServer = address;\n    dispatch_async")
    edit(nav, "            __block NSDictionary *metadata = self.task.metadata;",
         """            NSMutableDictionary *metadata = [self.task.metadata mutableCopy];
            // Never trust an endpoint supplied by downloaded metadata.
            [metadata removeObjectForKey:@"oxDirectAddress"];
            if (self.task.oxServer.length) metadata[@"oxDirectAddress"] = self.task.oxServer;""")
    jli = '        margv[++margc] = [launchTarget[@"id"] UTF8String];'
    edit("Natives/JavaLauncher.m", jli, jli + """
        if (!launchJar && [launchTarget[@"oxDirectAddress"] length]) {
            margv[++margc] = [launchTarget[@"oxDirectAddress"] UTF8String];
        }""")

    java = "JavaApp/src/launcher/net/kdt/pojavlaunch/"
    edit(java + "PojavLauncher.java", "Tools.launchMinecraft(account, version);",
         "Tools.launchMinecraft(account, version, args.length == 3 ? args[2] : null);")
    edit(java + "Tools.java", "launchMinecraft(MinecraftAccount profile, final JMinecraftVersionList.Version versionInfo)",
         "launchMinecraft(MinecraftAccount profile, final JMinecraftVersionList.Version versionInfo, String oxServer)")
    args = "        String[] launchArgs = getMinecraftArgs(profile, versionInfo);"
    edit(java + "Tools.java", args, args + """
        if (oxServer != null && !oxServer.isEmpty()) {
            int offset = launchArgs.length;
            launchArgs = java.util.Arrays.copyOf(launchArgs, offset + 2);
            launchArgs[offset] = "--quickPlayMultiplayer";
            launchArgs[offset + 1] = oxServer;
        }""")
