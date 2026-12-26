cask "tokenotch" do
  version "1.5.1"
  sha256 "a673b93bfe04acb21092ed293718d034c168a8c8771d15f1166acc210dcd910d"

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
