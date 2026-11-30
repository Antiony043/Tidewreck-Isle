# 游戏音效

角色五类脚步及五类个人动作音效单独记录在[player/SOURCE.md](player/SOURCE.md)，与环境/配乐分属Effects及Music/Ambient总线。

2026-11-08原创鸣囊者三段预警/鸣叫/挥击及巢卫五段胸光/扑进/重击/受击/死亡声，均为标准库固定种子合成，无外部采样；来源和复建分别见[鸣囊者](../sprites/unknown/SOURCE.md#caller)、[巢卫](../sprites/unknown/SOURCE.md#warden)。它们播放在Effects，音频完成不驱动规则结算；实际混音和听觉另验。

`music_menu.wav`、`music_explore.wav`、`music_night.wav`、`music_human.wav`、`music_unknown.wav`、`music_rescue.wav`、`music_ending.wav` 为2026-11-08本项目原创的七段循环配乐，围绕共同的D小调动机构成菜单、平静、夜间、人类、未知、救援与尾声主题，12—15秒，22050Hz/16位单声道。`ambient_coast/forest/village/wetland/ridge/station/storm/night.wav` 为同日原创的八段8秒地表环境/昼夜分层；洞内继续使用下列两段独立环境。`ui_click.wav` 是同日原创的短界面确认音。以上16个文件由 `assets/audio/compose_soundscape.py` 以Python标准库确定性合成，不含外部采样、第三方旋律或语音，允许随本项目使用、修改与分发。脚本支持 `--output <目录>` 复建，不需要生成模型或外部服务。资产生成、实际混音信号与人类听觉验收分别记录，不能相互替代。

2026-11-08 原创 `human_alert.wav`、`human_melee.wav`、`human_bow_draw.wav`、`human_brute.wav` 分别为人类警戒喊话音形、0.9秒挥棍预警、0.9秒弓弦拉紧和1.1秒重装蓄力/金属响。由 `assets/sprites/characters/draw_humans.py` 用低频谐波及包络合成，22050Hz/16位单声道，无第三方录音或语音样本；中文警戒/攻击文字提供可读等效提示。可随本项目使用、修改、分发。

`dog_growl.wav`为同日原创0.6秒低吼，先于常态野犬扑咬；来源、许可及确定性复建见[原创野犬](../sprites/animals/SOURCE.md)。无第三方录音。

`cave_resonance.wav` 与 `cave_tidal.wav` 于 2026-11-08 为本项目原创合成的洞内环境循环，使用低频谐波、带限噪声和稀疏衰减滴水声；无外部录音或第三方采样。单声道 22050 Hz、16 位、8 秒，运行时使用独立副本循环播放，允许随项目使用、修改和分发。可由仓库内 `assets/sprites/environment/draw_caves.py` 确定性重建。

`boar_warning.wav` 于 2026-11-06 为本项目原创合成，用于野猪冲撞前的低吼。声音由低频振荡与噪声合成。可随游戏使用、修改和分发。

`radio_squelch.wav` 于 2026-11-06 为本项目原创合成，用于机房呼叫时的短波杂音与回授音。由两次带限噪声和短振荡脉冲组成，可随游戏使用、修改和分发。

海湾守火时的双音提示 `signal_bell.wav` 为本项目于 2026-11-06 合成，两次衰减振荡叠加，允许随本游戏使用、修改和分发。

救生哨 `signal_whistle.wav` 使用带颤音的短音；响罐 `tin_decoy.wav` 使用三次衰减的金属振荡与噪声。两者于 2026-11-06 为本项目原创合成，允许随本游戏使用、修改和分发。

接应艇短笛 `skiff_horn.wav` 为本项目于 2026-11-06 合成的两声低频谐波鸣笛，允许随本游戏使用、修改和分发。

`listener_warning.wav` 于2026-11-07为本项目原创合成，使用短促呼吸噪声与上扬低频振荡，作为听行者挥爪前的0.62秒空间预警；允许随本游戏使用、修改和分发。
