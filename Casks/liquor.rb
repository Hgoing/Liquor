cask "liquor" do
  arch arm: "arm64"

  version "1.5.2"
  sha256 "b218c2fe5b3537370cb6b3e55e320248c888d323a50d3511b5de1343c30aa836"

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
