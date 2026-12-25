cask "liquor" do
  arch arm: "arm64"

  version "1.4.0"
  sha256 "58326b6ba5a3df7d059bebc3df9195128535879b438d304d7eae9c5ee89f3fe5"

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
