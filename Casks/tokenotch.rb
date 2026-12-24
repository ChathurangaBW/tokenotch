cask "tokenotch" do
  version "1.4.4"
  sha256 "fdaf5d9b17ac430c1f75488164745fd577433bcdc86d96783aba9c9d4540c6d5"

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
