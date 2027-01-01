# `version` and `sha256` are written by scripts/package-release.sh (see docs/RELEASING.md).
cask "hls-stream-player" do
  version "1.3.2"
  sha256 "be2a7b89598e6caef22e1917607f9c2e4612ff0480b82b8732c1e7d1e3227446"

  url "https://github.com/yavuzKomecoglu/hls-stream-player/releases/download/v#{version}/HLSStreamPlayer-#{version}-macOS.zip"
  name "HLS Stream Player"
  desc "Player for HLS streams, M3U playlists and Xtream Codes accounts"
  homepage "https://github.com/yavuzKomecoglu/hls-stream-player"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "HLSStreamPlayer.app"

  uninstall quit: "com.hlsstreamplayer.mac"

  zap trash: [
    "~/Library/Application Support/HLS Stream Player",
    "~/Library/Caches/com.hlsstreamplayer.mac",
    "~/Library/HTTPStorages/com.hlsstreamplayer.mac",
    "~/Library/Preferences/com.hlsstreamplayer.mac.plist",
    "~/Library/Saved Application State/com.hlsstreamplayer.mac.savedState",
  ]

  caveats <<~EOS
    HLS Stream Player is open source and not notarized by Apple, so macOS blocks the first launch.
    Open it once, then choose System Settings > Privacy & Security > Open Anyway.
  EOS
end
