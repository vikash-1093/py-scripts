#!/bin/bash

echo "🔁 Updating APT repositories..."
sudo apt-get update

echo "🩹 Fixing broken installs..."
sudo apt-get install --fix-broken -y

echo "⬆️ Forcing full upgrade (including phased updates)..."
sudo apt-get -o APT::Get::Always-Include-Phased-Updates=true dist-upgrade -y

echo "🧹 Autoremoving unused packages..."
sudo apt-get autoremove -y

echo "🧼 Cleaning local cache..."
sudo apt-get autoclean -y

echo "✅ System update complete!"

