#!/bin/bash
# Status report of this host (software updates, last backup) as one syslog line, tag "rpi-report".
# Nothing gets installed; only the package lists are refreshed (REPORT_APT_UPDATE=no to skip).
cd "$(dirname "$0")"
# cron has a short PATH (pihole lives in /usr/local/bin)
PATH="$PATH:/usr/local/bin:/usr/sbin:/sbin"
[ -f ../rpi-backup-config.sh ] && . ../rpi-backup-config.sh

# in a subshell: os-release sets NAME, which would replace the backup name
read -r ID VERSION_ID VERSION_CODENAME <<< "$(. /etc/os-release; echo "$ID $VERSION_ID $VERSION_CODENAME")"
case "$VERSION_CODENAME" in   # end of (LTS) security support
  stretch) until=2022-06-30 ;;
  buster) until=2024-06-30 ;;
  bullseye) until=2026-08-31 ;;
  bookworm) until=2028-06-30 ;;
  trixie) until=2030-06-30 ;;
  *) until= ;;
esac
supported=unknown
if [ -n "$until" ]; then
  [[ "$(date +%F)" > "$until" ]] && supported=no || supported=yes
fi
out="type=status os=$ID os_version=$VERSION_ID codename=$VERSION_CODENAME support_until=${until:-unknown} supported=$supported"

kernel=$(uname -r)
reboot=no
[ -f /var/run/reboot-required ] && reboot=yes
[ -d "/lib/modules/$kernel" ] || reboot=yes
if [[ $kernel == *-* ]]; then
  newest=$(ls /lib/modules 2>/dev/null | grep -E -- "-${kernel##*-}\$" | sort -V | tail -1)
  [ -n "$newest" ] && [ "$newest" != "$kernel" ] && reboot=yes
fi
out="$out arch=$(uname -m) kernel=$kernel reboot=$reboot uptime_days=$(( $(cut -d. -f1 /proc/uptime) / 86400 ))"

if command -v apt-get >/dev/null; then
  lists=skipped
  if [ "$REPORT_APT_UPDATE" != "no" ]; then
    apt-get update -qq >/dev/null 2>&1 && lists=ok || lists=failed
  fi
  pending=$(apt-get -s dist-upgrade 2>/dev/null | grep '^Inst ')
  updates=$(printf '%s' "$pending" | grep -c '^Inst ')
  out="$out lists=$lists updates=$updates"
  # Raspbian does not label security updates, so there is no number to report
  [ "$ID" != "raspbian" ] && out="$out security=$(printf '%s' "$pending" | grep -ci securi)"
fi

if command -v pihole >/dev/null; then
  v=$(pihole -v 2>/dev/null)
  out="$out app=pihole app_version=$(printf '%s' "$v" | awk '/^Core/{print $4}') app_outdated=$(printf '%s\n' "$v" | awk '/version is/{gsub(/\)/,""); if ($4 != $6) n++} END{print n+0}')"
fi

# age of the newest image on the share: also catches a backup which never runs
if [ -n "$SMB_MOUNT" ]; then
  NAME=${NAME:-$HOSTNAME}
  if list=$(smbclient -U "$USER" "$SMB_MOUNT" -c "cd /$TARGET/;ls" 2>/dev/null); then
    last=$(printf '%s' "$list" | grep -oE "$NAME-[0-9]{8}(-[0-9]{4})?-img\.gz( |$)" | cut -d- -f2 | cut -c1-8 | sort | tail -1)
    out="$out backup_share=ok"
    if [ -n "$last" ]; then
      out="$out backup_last=$last backup_age_days=$(( ($(date +%s) - $(date -d "$last" +%s)) / 86400 ))"
    else
      out="$out backup_last=none"
    fi
  else
    out="$out backup_share=failed"
  fi
fi

logger -t rpi-report -- "$out"
echo "$out"
