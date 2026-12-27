#!/bin/bash
cd "$(dirname "$0")"
. ../rpi-backup-config.sh

if [ "x$AUTO_UPDATE" == "xyes" ]; then
    git pull
fi

./backup.sh
rc=$?

if [ "x$REPORT" == "xyes" ]; then
  ./report.sh
fi
exit $rc
