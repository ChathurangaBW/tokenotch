cask "tokenotch" do
  version "1.5.0"
  sha256 "59aa84770b18c48fa06e1901c8a8fff0bccffd6ef5efae297e58fb99a12003a0"

  url "https://github.com/ChathurangaBW/tokenotch/releases/download/v#{version}/Tokenotch.zip"
  name "Tokenotch"
  desc "Menu bar app showing Claude usage"
  homepage "https://github.com/ChathurangaBW/tokenotch"

  livecheck do
    url :url
    strategy :github_latest
  end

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
