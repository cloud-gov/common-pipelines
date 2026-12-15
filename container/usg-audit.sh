#!/bin/bash
set -eo pipefail

retry() {
  local n=1 max=3 delay=15
  until "$@"; do
    if [ $n -ge $max ]; then
      echo "Command failed after $max attempts: $*"
      return 1
    fi
    echo "Attempt $n failed, retrying in ${delay}s..."
    sleep $delay
    n=$((n + 1))
  done
}

# set up dir and file
touch audit/$IMAGENAME-audit.html
touch audit/$IMAGENAME-audit.xml

echo "Configuring ua attach config"
cat <<EOF >> ua-attach-config.yaml
token: $UBUNTU_ADVANTAGE_TOKEN
enable_services:
- usg
- esm-infra
EOF

apt-get -qq update
apt-get -y -qq upgrade
apt-get -y -qq install --no-install-recommends \
  ubuntu-advantage-tools \
  ca-certificates \
  python3-pip

echo "UA attaching"
ua attach --attach-config ua-attach-config.yaml || true

apt-get -y -qq install --no-install-recommends usg

echo "installing bs4"
# Install the python library BeautifulSoup to parse html
retry python3 -m pip install --retries 3 --timeout 60 beautifulsoup4

#fix file permissions after running apt so audit passes properly
find /var/log -perm /137 ! -name '*[bw]tmp' ! -name '*lastlog' -type f -exec chmod 640 '{}' \;

#fix file owner permissions
if [ -d "/usr/lib/dbus-1.0" ]; then
  echo "updating dbus file owner permissions"
  chown -R root:root /usr/lib/dbus-1.0/
else
  echo "skipping dbus file owner changes; directory does not exist"
fi


# Run audit and put html results into audit.html file
echo "running audit"
usg audit --tailoring-file $TAILORINGFILE --html-file $PWD/audit/$IMAGENAME-audit.html --results-file $PWD/audit/$IMAGENAME-audit.xml

# Parse the resulting audit.html file looking for pass/fail via a python script
if [ "$(./common-pipelines/container/parse_usg_audit_html.py --inputfile audit/$IMAGENAME-audit.html)" == "failed" ]
then
  echo "Container hardening audit FAILED"
  exit 1
fi

echo "Container hardening audit PASSED"
