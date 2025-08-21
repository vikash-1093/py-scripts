#!/bin/bash

echo "🚀 Starting full system maintenance..."

sudo apt-get update
sudo apt-get install --fix-broken -y
sudo apt-get -o APT::Get::Always-Include-Phased-Updates=true dist-upgrade -y
sudo apt-get autoremove -y
sudo apt-get autoclean -y

echo "🔄 Refreshing Snap packages..."
sudo snap refresh

echo "✅ All tasks completed!"

