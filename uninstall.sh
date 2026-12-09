#!/bin/bash
# Removes dim, dim saver and the background helper.
LABEL="com.mariam.dim.helper"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -f "$HOME/Library/Application Support/dim/dim-helper"
rm -rf "$HOME/Library/Screen Savers/dim saver.saver"
pkill -x dim 2>/dev/null || true
rm -rf "$HOME/Applications/dim.app"
killall legacyScreenSaver 2>/dev/null || true
echo "dim removed. Your focus history and photo are kept in ~/Library/Application Support/dim."
