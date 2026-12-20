cask "mac-audio-focus" do
  version "4.2.0"
  sha256 "8e933fb558cb5e222b2834a1c61283cdc22c98425db353cc72042a06eee84f4b"

  url "https://github.com/Funning0423/MacAudioFocus/releases/download/v#{version}/MacAudioFocus-v#{version}-macOS-arm64.zip"
  name "MacAudioFocus"
  name "音频焦点助手"
  desc "Pause background media while the microphone is in use"
  homepage "https://github.com/Funning0423/MacAudioFocus"

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "MacAudioFocus.app"

  zap trash: [
    "~/Library/LaunchAgents/com.shineanl.mac-audio-focus.plist",
    "~/Library/Logs/MacAudioFocus.log",
    "~/Library/Preferences/com.shineanl.mac-audio-focus.plist",
  ]
end
