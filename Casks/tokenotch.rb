cask "tokenotch" do
  version "1.4.3"
  sha256 "d4aa63b5a8373ecf29e26ae77f57d496ed9dd08ee674c4ed10352df2609874c1"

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
