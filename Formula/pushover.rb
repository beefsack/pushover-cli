class Pushover < Formula
  desc "Lightweight CLI for sending Pushover notifications via curl"
  homepage "https://github.com/beefsack/pushover-cli"
  license "MIT"
  head "https://github.com/beefsack/pushover-cli.git", branch: "main"

  def install
    bin.install "bin/pushover"
  end

  test do
    assert_match "pushover ", shell_output("#{bin}/pushover --version")
  end
end
