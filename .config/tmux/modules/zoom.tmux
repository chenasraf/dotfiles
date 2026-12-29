%hidden MODULE_NAME="panezoom"

set -gq "@catppuccin_${MODULE_NAME}_icon" ""
set -gqF "@catppuccin_${MODULE_NAME}_color" "#{E:@thm_yellow}"
set -gq "@catppuccin_${MODULE_NAME}_text" "#[fg=#{E:@catppuccin_status_${MODULE_NAME}_icon_bg}]▌#[fg=#{E:@catppuccin_status_${MODULE_NAME}_text_fg}]zoomed"

source -q "${TMUX_PLUGINS_DIR}/*/utils/status_module.conf"
