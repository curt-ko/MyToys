#!/bin/bash
# 建立只給 MyToys 用的自簽憑證（選用，只要執行一次）
#   ./setup-signing.sh
# 有了它，之後更新 MyToys 就不用重新打開系統權限。
# 私密金鑰只放在這台 Mac 的「登入」鑰匙圈，設成不能匯出，也不會加進系統的信任清單。
set -euo pipefail

NAME="MyToys Local Signing"
KEYCHAIN="$(security login-keychain | sed 's/^ *"//; s/"$//')"

if security find-identity -p codesigning "$KEYCHAIN" | grep -q "\"$NAME\""; then
  echo "憑證已經存在，不用再建立。"; exit 0
fi

umask 077
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
PASS="$(/usr/bin/openssl rand -hex 16)"
export PASS
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 3650 \
  -config "$TMP/cert.cnf" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
  -out "$TMP/id.p12" -passout env:PASS
# 不加 -A / -T：每次簽章系統都會問，其他程式不能偷偷用這把鑰匙冒充 MyToys
security import "$TMP/id.p12" -k "$KEYCHAIN" -P "$PASS" -x >/dev/null
echo "✅ 已建立憑證「$NAME」。接著執行 ./install.sh。"
