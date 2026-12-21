cask "mac-mouse-center" do
  version "4.0.0"
  sha256 "4d90785707f649b969cc744a8880d1624dc838f0093480c0ab235aaac2b22df6"

  url "https://github.com/WhiteCatNa/mac-mouse-center/releases/download/v#{version}/MacMouseCenter-#{version}-macos-universal.dmg"
  name "Mac Mouse & Keyboard Center"
  desc "Native macOS menu bar control center for all mice and external keyboards"
  homepage "https://github.com/WhiteCatNa/mac-mouse-center"

  depends_on macos: ">= :ventura"

  app "MacMouseCenter.app"
  binary "#{appdir}/MacMouseCenter.app/Contents/MacOS/mac-mouse-center"

  zap trash: [
    "~/.config/mac-mouse-center",
    "~/Library/LaunchAgents/io.github.whitecatna.mac-mouse-center.plist",
  ]
end
