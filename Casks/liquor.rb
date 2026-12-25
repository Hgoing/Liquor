cask "liquor" do
  arch arm: "arm64"

  version "1.5.1"
  sha256 "b59fe0238164fa5236377d5b83ade85309b5d0b86c42e95d633a0af56d4d7934"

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
