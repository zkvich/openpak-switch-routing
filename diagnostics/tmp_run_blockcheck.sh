#!/bin/sh
cd /opt/zapret2 || exit 1
export BATCH=1
export SKIP_DNSCHECK=1
export DOMAINS="openpak.org"
export IPVS=4
export ENABLE_HTTP=0
export ENABLE_HTTPS_TLS12=1
export ENABLE_HTTPS_TLS13=1
export ENABLE_HTTP3=0
export CURL_HTTPS_GET=1
export CURL_MAX_TIME=6
export SCANLEVEL=quick
export REPEATS=1
export PARALLEL=0
./blockcheck2.sh
