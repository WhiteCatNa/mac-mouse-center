cask "mac-mouse-center" do
  version "4.0.0"
  sha256 "edd2d33f322996208a702cc0921c7000785baa55c4a6091bdf2bd4df167705fb"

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
