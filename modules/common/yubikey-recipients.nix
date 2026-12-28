# YubiKey PIV（age-plugin-yubikey）および復旧用の age 公開鍵（recipient）一覧。
# 公開鍵のみを記載し、秘密鍵はリポジトリに入れない。
#
# 主系 YubiKey と予備 YubiKey の双方を登録しておくことで、YubiKey 未接続のまま
# 両系宛てに暗号化でき、復号・復旧はいずれか 1 本の YubiKey で行える。
# 生成・登録手順は docs/yubikey-vault.md を参照。
#
# 記述例:
#   "age1yubikey1..." # yubikey-main
#   "age1yubikey1..." # yubikey-backup
[ ]
