#!/bin/bash
apt-get update -qq && apt-get install -y python3-paramiko > /dev/null 2>&1
echo "paramiko installed successfully"
