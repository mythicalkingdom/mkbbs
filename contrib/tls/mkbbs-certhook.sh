#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# mkbbs-certhook.sh - gives mklisten its own copy of a Let's Encrypt certificate, again after every renewal.
#
#   Let's Encrypt (certbot) keeps the certificate in /etc/letsencrypt/live/<name>/, readable by root only; mklisten and mk run as the user mkbbs and cannot read it, and
#   it is better not to open that folder to them.  This script, run by certbot as root after each renewal (a "deploy hook"), copies fullchain.pem and privkey.pem to a
#   folder of its own that only root and the group mkbbs can read.  mk reads the files again at each call, so the next caller already has the new certificate: nothing
#   needs to be restarted.
#
# Install it (as root), once:
#   install -m 755 /usr/share/mkbbs/tls/mkbbs-certhook.sh /etc/letsencrypt/renewal-hooks/deploy/mkbbs
#   /etc/letsencrypt/renewal-hooks/deploy/mkbbs /etc/letsencrypt/live/bbs.example.org      (copies the certificate now)
# and give mklisten.json  "tls": { "cert": "/etc/ssl/mkbbs/fullchain.pem", "key": "/etc/ssl/mkbbs/privkey.pem" }  (MKLISTEN.md).  Check it:   mklisten -c mklisten.json -t
#
# certbot calls it with RENEWED_LINEAGE (the live folder) and RENEWED_DOMAINS in the environment.  By hand give the live folder as the argument.
# Settings, in the environment or in /etc/default/mkbbs-certhook (shell syntax):
#   MKBBS_TLS_DIR=/etc/ssl/mkbbs     where the copy goes
#   MKBBS_GROUP=mkbbs                the group that may read the key
#   MKBBS_DOMAIN=                    only act for this domain: certbot runs the hooks for every certificate it renews, so with several certificates set it (blank = every one)
# The copy is made only when the key belongs to the certificate (checked with openssl when there is one); the files are written under a temporary name and moved into
# place, so a caller never sees half a file.  Exit: 0 done or not meant for us, 1 error.
set -e
[ -r /etc/default/mkbbs-certhook ] && . /etc/default/mkbbs-certhook
DEST=${MKBBS_TLS_DIR:-/etc/ssl/mkbbs}
GROUP=${MKBBS_GROUP:-mkbbs}
LIVE=${1:-$RENEWED_LINEAGE}

say() { echo "mkbbs-certhook: $*"; command -v logger > /dev/null 2>&1 && logger -t mkbbs-certhook "$*" || true; }
die() { say "$*" >&2; exit 1; }

[ -n "$LIVE" ] || die "no certificate folder: certbot gives it as RENEWED_LINEAGE, by hand give /etc/letsencrypt/live/<name> as the argument"
if [ -n "$MKBBS_DOMAIN" ] && [ -n "$RENEWED_DOMAINS" ]; then
  case " $RENEWED_DOMAINS " in
    *" $MKBBS_DOMAIN "*) ;;
    *) exit 0;;                                   # another certificate was renewed: not ours
  esac
fi
[ "$(id -u)" = 0 ] || die "run it as root (certbot does)"
[ -r "$LIVE/fullchain.pem" ] && [ -r "$LIVE/privkey.pem" ] || die "$LIVE/fullchain.pem or privkey.pem cannot be read"
getent group "$GROUP" > /dev/null 2>&1 || die "the group $GROUP does not exist (the package makes it; or set MKBBS_GROUP)"

if command -v openssl > /dev/null 2>&1; then     # the key must belong to the certificate: a half renewed set is not copied
  a=$(openssl x509 -in "$LIVE/fullchain.pem" -noout -pubkey 2> /dev/null | openssl sha256 2> /dev/null) || a=x
  b=$(openssl pkey -in "$LIVE/privkey.pem" -pubout 2> /dev/null | openssl sha256 2> /dev/null) || b=y
  [ "$a" = "$b" ] || die "the key in $LIVE does not belong to its certificate: nothing copied"
fi

umask 077
install -d -m 750 -o root -g "$GROUP" "$DEST"
tmp=$(mktemp -d "$DEST/.new.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
install -m 644 -o root -g root "$LIVE/fullchain.pem" "$tmp/fullchain.pem"
install -m 640 -o root -g "$GROUP" "$LIVE/privkey.pem" "$tmp/privkey.pem"
mv -f "$tmp/privkey.pem" "$DEST/privkey.pem"       # the key first: a caller between the two moves has a new key with the old certificate for a moment at worst
mv -f "$tmp/fullchain.pem" "$DEST/fullchain.pem"
say "copied the certificate of $LIVE to $DEST (the key readable by the group $GROUP only)"
