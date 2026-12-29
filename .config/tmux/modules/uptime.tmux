%hidden MODULE_NAME="uptime"

# Catppuccin builds this module when the plugin loads; these replace its icon
# and text, and the source below builds it again from them.
set -gq "@catppuccin_${MODULE_NAME}_icon" "󰔟"
set -gq "@catppuccin_${MODULE_NAME}_text" "#[fg=#{E:@catppuccin_status_${MODULE_NAME}_icon_bg}]▌#[fg=#{E:@catppuccin_status_${MODULE_NAME}_text_fg}]#(uptime | sed 's/^[^,]*up *//; s/, *[[:digit:]]* user.*//; s/ day.*, */d /; s/ hr\\(s*\\).*/h/; s/ min\\(s*\\).*/m/; s/ sec\\(s*\\).*/s/; s/\\([0-9]\\{1,2\\}\\):\\([0-9]\\{1,2\\}\\)/\\1h \\2m/;')"

source -q "${TMUX_PLUGINS_DIR}/*/utils/status_module.conf"
