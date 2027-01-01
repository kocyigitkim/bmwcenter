const fs = require("fs");
const path = require("path");
const { withXcodeProject, withPodfile, withDangerousMod } = require("@expo/config-plugins");

const swiftFlags = [
  "-Xfrontend",
  "-disable-autolink-framework",
  "-Xfrontend",
  "SwiftUICore",
];

module.exports = function withSwiftUICoreAutolinkFix(config) {
  config = withXcodeProject(config, (mod) => {
    const configurations = mod.modResults.pbxXCBuildConfigurationSection();
    for (const [key, value] of Object.entries(configurations)) {
      if (key.endsWith("_comment") || !value.buildSettings) continue;
      value.buildSettings.ENABLE_DEBUG_DYLIB = "NO";
    }
    return mod;
  });

  config = withDangerousMod(config, ["ios", async (mod) => {
    const projectPath = path.join(mod.modRequest.platformProjectRoot, "QuickCar.xcodeproj", "project.pbxproj");
    const contents = await fs.promises.readFile(projectPath, "utf8");
    const fixed = contents.replace(/OTHER_SWIFT_FLAGS = \([\s\S]*?\);/g, (setting) => {
      const configuration = setting.includes("EXPO_CONFIGURATION_RELEASE")
        ? "EXPO_CONFIGURATION_RELEASE"
        : setting.includes("EXPO_CONFIGURATION_DEBUG")
          ? "EXPO_CONFIGURATION_DEBUG"
          : null;
      const inherited = setting.includes("$(inherited)");
      const flags = [
        ...(inherited ? ['"$(inherited)"'] : []),
        ...(configuration ? ['"-D"', `"${configuration}"`] : []),
        ...swiftFlags.map((flag) => `"${flag}"`),
      ];
      return `OTHER_SWIFT_FLAGS = (${flags.join(", ")});`;
    });
    await fs.promises.writeFile(projectPath, fixed);
    return mod;
  }]);

  return withPodfile(config, (mod) => {
    const loop = `  installer.pods_project.targets.each do |target|\n    target.build_configurations.each do |build_config|\n      flags = build_config.build_settings['OTHER_SWIFT_FLAGS'] || '$(inherited)'\n      flags = flags.join(' ') if flags.is_a?(Array)\n      flags += ' ${swiftFlags.join(" ")}'\n      build_config.build_settings['OTHER_SWIFT_FLAGS'] = flags.strip\n    end\n  end`;
    let contents = mod.modResults.contents.replace(
      /\n  installer\.pods_project\.targets\.each do \|target\|[\s\S]*?\n  end(?=\n    react_native_post_install)/,
      "",
    );
    contents = contents.replace(
      /(    react_native_post_install\([\s\S]*?\n    \)\n)/,
      `$1${loop}\n`,
    );
    mod.modResults.contents = contents;

    return mod;
  });
};
