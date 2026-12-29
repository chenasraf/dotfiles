%hidden MODULE_NAME="time"

set -gq "@catppuccin_${MODULE_NAME}_icon" "󰅐"
set -gqF "@catppuccin_${MODULE_NAME}_color" "#{E:@thm_blue}"
set -gq "@catppuccin_${MODULE_NAME}_text" "#[fg=#{E:@catppuccin_status_${MODULE_NAME}_icon_bg}]▌#[fg=#{E:@catppuccin_status_${MODULE_NAME}_text_fg}]%H:%M:%S"

source -q "${TMUX_PLUGINS_DIR}/*/utils/status_module.conf"
