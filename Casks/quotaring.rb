cask "quotaring" do
  version "2.1.1"
  sha256 "b3344fe92da316aefcf1f45d3a3accad29362c672b29dc6d91ad2b1cce72475b"

  url "https://github.com/addozhang/QuotaRing/releases/download/v#{version}/QuotaRing-#{version}.dmg"
  name "QuotaRing"
  desc "Battery-style macOS menu bar app and desktop widgets for your AI quotas"
  homepage "https://github.com/addozhang/QuotaRing"

  depends_on macos: ">= :sonoma"

  app "QuotaRing.app"

  zap trash: [
    "~/Library/Preferences/app.solocraft.quotaring.plist",
    "~/Library/Preferences/app.solocraft.copilotquota.plist",
  ]
end
