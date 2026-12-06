cask "san" do
  version "1.0.0"
  sha256 :no_check

  url "https://github.com/icksannugrahaa/san/releases/download/v#{version}/SAN.dmg"
  name "SAN"
  desc "Sandroid Assistant Notch — AI coding agent & productivity companion"
  homepage "https://san.sandroid.my.id"

  depends_on macos: ">= :sequoia"

  app "SAN.app"

  zap trash: [
    "~/Library/Application Support/SAN",
    "~/Library/Caches/id.my.sandroid.san",
    "~/Library/Preferences/id.my.sandroid.san.plist",
  ]
end
