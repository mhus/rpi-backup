#!/bin/bash
cd "$(dirname "$0")"
. ../rpi-backup-config.sh

# an error of dd or gzip must fail the backup, not only one of smbclient
set -o pipefail

NAME=${NAME:-$HOSTNAME}
FILE=${FILE:-$NAME-$(date +"%Y%m%d-%H%M")-img.gz}
DD_BS=${BS:-100M}
SMB_BUFFER=${SMB_BUFFER:-1024000}
SMB_PROTOCOL=${SMB_PROTOCOL:-SMB3}
NICE=${NICE:-15}

removeFile() {
  echo "Remove File"
  sleep 30
  smbclient -U $USER $SMB_MOUNT -c "cd /$TARGET/;del $FILE.part"
}

if [ -x ../rpi-backup-start.sh ]; then
  echo $(date +"%Y-%m-%d %H-%M-%S") Backup start script
  ../rpi-backup-start.sh
fi

echo $(date +"%Y-%m-%d %H-%M-%S") Backup to $FILE
RESULT=ok
# Upload as .part and rename after success: a half written image never looks like a backup
smb() {
  smbclient -U $USER $SMB_MOUNT -c "cd /$TARGET/;$1" 2>/dev/null
}
size() {
  smb "ls $1" | awk -v f="$1" '$1 == f {print $3}'
}
# left over from an aborted run
smb "del $NAME-*-img.gz.part" >/dev/null

nice -n $NICE dd if=/dev/mmcblk0 bs=$DD_BS | nice -n $NICE gzip - | nice -n $NICE smbclient -U $USER -m $SMB_PROTOCOL -b $SMB_BUFFER $SMB_MOUNT -c "cd /$TARGET/;put - $FILE.part" || RESULT=failed

BYTES=$(size $FILE.part)
BYTES=${BYTES:-0}
[ "$BYTES" -gt 0 ] || RESULT=failed
if [ $RESULT == ok ]; then
  [ -n "$(size $FILE)" ] && smb "del $FILE" >/dev/null
  smb "rename $FILE.part $FILE" >/dev/null
  [ "$(size $FILE)" == "$BYTES" ] || RESULT=failed
fi
[ $RESULT == ok ] || removeFile

if [ -x ../rpi-backup-end.sh ]; then
  echo $(date +"%Y-%m-%d %H-%M-%S") Backup end script
  ../rpi-backup-end.sh
fi

if [ "x$REPORT" == "xyes" ]; then
  logger -t rpi-report -- "type=backup result=$RESULT file=$FILE bytes=$BYTES"
fi

if [ $RESULT == ok ]; then
  echo $(date +"%Y-%m-%d %H-%M-%S") Backup OK $BYTES bytes
else
  echo $(date +"%Y-%m-%d %H-%M-%S") Backup FAILED
  exit 1
fi
