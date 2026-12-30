# Homebrew: to copy to Casks/ of getmaxi/homebrew-tap. version and sha256 are written by prepare.sh
cask "maxi-cloud" do
	version "1.0"
	sha256 "2317f8475328c10ce4be0db61a1df0591d04ffc00743b666237d7efad668fe6d"

	url "https://downloads.maxi.cloud/mac/#{version}/maxi-macos.zip"
	name "mAxI.cloud"
	desc "Personal cloud and AI platform in a virtual machine"
	homepage "https://maxi.cloud/"

	depends_on arch: :arm64
	depends_on macos: :ventura

	app "MaxiCloud.app"
	binary "#{appdir}/MaxiCloud.app/Contents/MacOS/MaxiCloud", target: "maxi-cloud"

	uninstall quit: "cloud.maxi.mac"

	# Only with brew uninstall --zap: the image and the data of the user
	zap trash: [
		"~/Library/Application Support/maxi.cloud",
		"~/Library/Preferences/cloud.maxi.mac.plist",
		"~/Library/Saved Application State/cloud.maxi.mac.savedState",
	]
end
