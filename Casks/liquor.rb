cask "liquor" do
  arch arm: "arm64"

  version "1.5.0"
  sha256 "e2a9c42fde6b960d927dd3776a1bda861f565dab098ab26b741fbaafbdae593a"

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
