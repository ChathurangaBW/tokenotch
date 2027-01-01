cask "tokenotch" do
  version "1.7.0"
  sha256 "f870ac5ea60ddbcec51257d010e930dffb848514e20fb34b9ab8a124f7bed0d1"

  url "https://github.com/ChathurangaBW/tokenotch/releases/download/v#{version}/Tokenotch.zip"
  name "Tokenotch"
  desc "Menu bar app showing Claude usage"
  homepage "https://github.com/ChathurangaBW/tokenotch"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates true
  depends_on macos: :sonoma

  app "Tokenotch.app"

  uninstall quit: "io.github.chathurangabw.tokenotch"

  zap trash: [
    "~/Library/Application Support/Tokenotch",
    "~/Library/Preferences/io.github.chathurangabw.tokenotch.plist",
  ]

  caveats <<~EOS
    Tokenotch is not notarized by Apple, so macOS blocks the first launch.
    To allow it, open System Settings > Privacy & Security and choose Open Anyway.

    It needs Claude Code: https://code.claude.com
  EOS
end
