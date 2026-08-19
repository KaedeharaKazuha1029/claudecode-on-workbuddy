@echo off
rem Double-click launcher for claude-workbuddy-switch.ps1
rem Usage:
rem   double-click (no args)  -> ON, model = deepseek-v4-flash (v4flash)
rem   claude-workbuddy-switch.bat glm-5.2   -> ON, model = glm-5.2
rem   claude-workbuddy-switch.bat -Off      -> OFF, restore settings + stop converter
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0claude-workbuddy-switch.ps1" %*
