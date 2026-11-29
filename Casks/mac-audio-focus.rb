cask "mac-audio-focus" do
  version "4.2.0"
  sha256 :no_check

  url "https://github.com/Funning0423/MacAudioFocus/releases/download/v#{version}/MacAudioFocus-v#{version}-macOS-arm64.zip"
  name "MacAudioFocus"
  name "音频焦点助手"
  desc "iOS-style zero-permission audio focus & microphone auto-pause daemon for macOS"
  homepage "https://github.com/Funning0423/MacAudioFocus"

  depends_on macos: ">= :sonoma"

  app "MacAudioFocus.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-cr", "#{appdir}/MacAudioFocus.app"],
                   sudo: false
  end

  zap trash: [
    "~/Library/LaunchAgents/com.shineanl.mac-audio-focus.plist",
    "~/Library/Logs/MacAudioFocus.log",
    "~/Library/Preferences/com.shineanl.mac-audio-focus.plist",
  ]
end
