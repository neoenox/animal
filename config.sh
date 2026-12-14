#!/usr/bin/env bash
# shellcheck disable=SC2034  # 他スクリプトが参照する定義集
# このチャンネルの固定設定。変更はここだけで済ませる（スクリプトに直書きしない）。
# shellcheck shell=bash

CHANNEL_NAME="${CHANNEL_NAME:-AI談義}"
CHANNEL_ID="${CHANNEL_ID:-UCeNhmMKOe82xz28fPRCULYw}"
AUTHUSER="${AUTHUSER:-2}"          # もち（Default）プロファイルで AI談義 を開けるインデックス
PUBLISH_TIME="${PUBLISH_TIME:-19:00}"  # 毎日の公開時刻（JST）
BGM_PATH="${BGM_PATH:-out/bgm_piano06.mp3}"
BGM_CREDIT='音楽：魔王魂「パピー」 https://maou.audio/bgm_piano06/'
DEFAULT_TAGS="#Shorts #AI談義"
