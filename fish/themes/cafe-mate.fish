# Cafe-Mate for Fish
# Deep espresso browns, warm caramel & crema, with roasted coffee tones.

set -l fg EAE0D5
set -l foam F7F1EA
set -l caramel CFA078
set -l latte F0DFCE
set -l crema DFCBB8
set -l cinnamon B8967A
set -l cocoa CCA98B
set -l amber D9A870
set -l mate A8947E
set -l terracotta B57260
set -l espresso 8C7563
set -l ash 786557
set -l autosuggestion 635246
set -l selection 3F3025

set -g fish_color_normal $fg
set -g fish_color_command $caramel --bold
set -g fish_color_param $fg
set -g fish_color_keyword $cinnamon --bold
set -g fish_color_quote $crema
set -g fish_color_redirection $amber --bold
set -g fish_color_end $cinnamon
set -g fish_color_comment $espresso
set -g fish_color_error $terracotta
set -g fish_color_gray $ash
set -g fish_color_selection $foam --background=$selection
set -g fish_color_search_match $foam --background=$selection
set -g fish_color_option $cocoa
set -g fish_color_operator $latte
set -g fish_color_escape $amber
set -g fish_color_autosuggestion $autosuggestion
set -g fish_color_cancel $terracotta --reverse
set -g fish_color_valid_path --underline
set -g fish_color_history_current --bold
set -g fish_color_cwd $caramel
set -g fish_color_cwd_root $terracotta
set -g fish_color_user $latte
set -g fish_color_host $cocoa
set -g fish_color_host_remote $amber
set -g fish_color_status $terracotta

set -g fish_pager_color_progress $ash
set -g fish_pager_color_background
set -g fish_pager_color_prefix $caramel --bold
set -g fish_pager_color_completion $fg
set -g fish_pager_color_description $espresso
set -g fish_pager_color_selected_background --background=$selection
set -g fish_pager_color_selected_prefix $latte --bold
set -g fish_pager_color_selected_completion $foam
set -g fish_pager_color_selected_description $cocoa
set -g fish_pager_color_secondary_background
set -g fish_pager_color_secondary_prefix $cinnamon
set -g fish_pager_color_secondary_completion $fg
set -g fish_pager_color_secondary_description $ash
