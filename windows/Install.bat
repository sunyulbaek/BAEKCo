@echo off
chcp 65001 >nul
title BAEKCo - Install
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install.ps1"
