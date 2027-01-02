# Zscaler - certificate installation on Mac OS

Tools to work with Zscaler certificates on Mac OS

## Background

I recently set up a new Mac in a work context, where traffic is tunneled through a Zscaler proxy.
This worked without issue for web browsing, email, Teams etc.
It would be fair to say that there was "some assembly required" for working with other tools, and I particularly ran into an issue with Azure CLI.

### Homebrew installation

Install homebrew from [brew.sh](https://brew.sh/) by running

```shell
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

which had installed the binary into `/opt/homebrew/bin/brew`

### Azure CLI installation via homebrew

Install Azure CLI [via homebrew](https://formulae.brew.sh/cask/azure-cli) by running

```shell
brew install azure-cli
```

which had installed the binary into `/opt/homebrew/bin/az`

## Reference

From Sergio Pereira:

- [zscaler-cert-app-store](https://github.com/sergitopereira/zscaler-cert-app-store) which uses Python
- [certuploader](https://github.com/sergitopereira/certuploader) which uses a single compiled Go binary
  (it also contains certificates; take yours from your IT department instead, as described [below](#a-process-which-worked-for-me))

From Azure:

- [Azure CLI behind a proxy](https://learn.microsoft.com/en-gb/cli/azure/use-azure-cli-successfully-troubleshooting#work-behind-a-proxy)
  This documentation assumes a path at

```shell
/usr/local/Cellar/azure-cli/<cliversion>/libexec/lib/python<version>/site-packages/certifi/cacert.pem
```

- this was not the case when brew was installed under `/opt`, or since Homebrew moved azure-cli to a cask (kept under `Caskroom`), hence the need for this array

```shell
HOMEBREW_PATHS=(
  "/opt/homebrew/Caskroom/azure-cli"
  "/usr/local/Caskroom/azure-cli"
  "/opt/homebrew/Cellar/azure-cli"
  "/usr/local/Cellar/azure-cli"
)
```

The script uses the newest version in the first of these that has a usable `cacert.pem`.

From Zscaler:

- [Adding Custom Certificate to an Application-Specific Trust Store](https://help.zscaler.com/zia/adding-custom-certificate-application-specific-trust-store)
- [Choosing the CA Certificate for SSL Inspection](https://help.zscaler.com/zia/choosing-ca-certificate-ssl-inspection)
- [Zscaler certificate tips](https://community.zscaler.com/zenith/s/question/0D54u00009evmlCCAQ/zscaler-certificate-tips)

## Design goals

- A bash script which I understand, and which throws no [shellcheck](https://github.com/koalaman/shellcheck) errors or warnings
- Idempotence - re-run the script with confidence
- A dry-run flag to know of changes ahead of time

## Local validation

Install the tools, then the local Git hooks:

```shell
brew install lefthook shellcheck bats-core
lefthook install
```

The pre-commit hook runs fast ShellCheck validation for staged shell files. The
pre-push hook runs the same checks as GitHub Actions: ShellCheck, the Bats test
suite, help output, and the dry-run path. The dry run needs `azure-cli` installed
with Homebrew. To run only the tests, use `./_test/run_tests.sh`.

Skip a hook only when you have a reason:

```shell
LEFTHOOK=0 git commit
LEFTHOOK=0 git push
git commit --no-verify
git push --no-verify
```

GitHub Actions CI is now on-demand instead of running automatically on every
push or pull request:

```shell
gh workflow run test.yml
```

## A process which worked for me

```shell
mkdir -p $HOME/.zscalerCerts
```

Download the certificates from your organization's (internal) IT documentation into

- $HOME/.zscalerCerts/ZscalerRootCertificate.crt
- $HOME/.zscalerCerts/zscalerCAbundle.pem

`zscalerCAbundle.pem` becomes the full list of authorities that curl, git, the AWS CLI and others trust, so do not use a copy from anywhere else.

If the documentation has no root certificate, and your organization manages your Mac, you can export the one it installed:

```shell
security find-certificate -c "Zscaler Root CA" -p /Library/Keychains/System.keychain > "$HOME/.zscalerCerts/ZscalerRootCertificate.crt"
```

Ask IT to confirm the fingerprint of the root certificate. The file must be in PEM form (text which starts with `-----BEGIN CERTIFICATE-----`):

```shell
openssl x509 -noout -fingerprint -sha256 -in "$HOME/.zscalerCerts/ZscalerRootCertificate.crt"
```

If IT does not provide a bundle, build it from the list which comes with macOS and that root certificate:

```shell
cat /etc/ssl/cert.pem "$HOME/.zscalerCerts/ZscalerRootCertificate.crt" > "$HOME/.zscalerCerts/zscalerCAbundle.pem"
```

Earlier versions of this README suggested downloading both files from a third-party GitHub repository, and checking only one fingerprint. That was wrong: it did not check the bundle, and the bundle decides what your tools trust. If you did that, replace both files as above, then run `./zscaler-mac.sh --azure-cli` again if you use it, because the Azure CLI bundle contains a copy of the root certificate.

```shell
./zscaler-mac.sh --azure-cli --dry-run
```

Review the output, and re-run without the `--dry-run` flag

```shell
./zscaler-mac.sh --azure-cli
```

## Working with `.zshrc`

You can choose to run the script above with the `--profile` flag

```shell
./zscaler-mac.sh --azure-cli --profile
```

Variables which the profile already sets are left as they are.

Earlier versions got two things wrong here, while reporting success. If you used one, check your profile:

- If the profile did not end in a newline, `export SSL_CERT_FILE=...` was joined to its last line, which broke both. Running the script again usually does not repair this; split the line by hand.
- An export in a comment, or a longer name such as `NIX_SSL_CERT_FILE`, counted as the variable being set, so its export was left out. Running the script again adds it. A comment after nested quotes or brackets, as in `A="$(echo "b")" # export SSL_CERT_FILE=...`, still counts; move such a comment to its own line first.

Or if you need to have a profile file which works on machines which may not have Zscaler certs, you may wish to use this block

```shell
if [ -d "$HOME/.zscalerCerts" ]; then
  export AWS_CA_BUNDLE="$HOME/.zscalerCerts/zscalerCAbundle.pem"
  export CURL_CA_BUNDLE="$HOME/.zscalerCerts/zscalerCAbundle.pem"
  export GIT_SSL_CAINFO="$HOME/.zscalerCerts/zscalerCAbundle.pem"
  export NODE_EXTRA_CA_CERTS="$HOME/.zscalerCerts/zscalerCAbundle.pem"
  export REQUESTS_CA_BUNDLE="$HOME/.zscalerCerts/azure-cacert.pem"
  export SSL_CERT_FILE="$HOME/.zscalerCerts/zscalerCAbundle.pem"
fi
```
