class Pushover < Formula
  desc "Lightweight CLI for sending Pushover notifications via curl"
  homepage "https://github.com/beefsack/pushover-cli"
  url "https://github.com/beefsack/pushover-cli/archive/refs/tags/v0.1.0.tar.gz"
  sha256 "139da4c4b8c13d6d0a767f6903016c5508eb304ed8d75528f6ec6ac0804f58f3"
  license "MIT"
  head "https://github.com/beefsack/pushover-cli.git", branch: "main"

  def install
    bin.install "bin/pushover"
  end

  test do
    assert_match "pushover ", shell_output("#{bin}/pushover --version")
  end
end
