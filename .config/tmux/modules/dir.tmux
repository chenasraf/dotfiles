%hidden MODULE_NAME="sessdir"

set -gq "@catppuccin_${MODULE_NAME}_icon" ""
set -gqF "@catppuccin_${MODULE_NAME}_color" "#{E:@thm_blue}"
set -gq "@catppuccin_${MODULE_NAME}_text" "#[fg=#{E:@catppuccin_status_${MODULE_NAME}_icon_bg}]▌#[fg=#{E:@catppuccin_status_${MODULE_NAME}_text_fg}]#{=/-32/...:#{s|$USER|~|:#{b:pane_current_path}}}"

source -q "${TMUX_PLUGINS_DIR}/*/utils/status_module.conf"
