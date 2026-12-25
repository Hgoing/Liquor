cask "liquor" do
  arch arm: "arm64"

  version "1.3.0"
  sha256 "7679e0ad4918dbff17fb7a7f82f53ecc41dc711ae4fe524e8b3b12b556dc765f"

  url "https://github.com/Hgoing/Liquor/releases/download/v#{version}/Liquor-#{version}-macos-arm64.zip"
  name "Liquor"
  desc "Native macOS Windows PC Manager for Apple Silicon (Wine 10 + DXMT + DXVK)"
  homepage "https://github.com/Hgoing/Liquor"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64

  app "Liquor.app"

  zap trash: [
    "~/Library/Application Support/Liquor",
    "~/Library/Preferences/io.github.hgoing.liquor.plist",
  ]
end
