%hidden MODULE_NAME="session"

# Catppuccin builds this module when the plugin loads; these replace its icon
# and text, and the source below builds it again from them.
set -gq "@catppuccin_${MODULE_NAME}_icon" ""
set -gq "@catppuccin_${MODULE_NAME}_text" "#[fg=#{E:@catppuccin_status_${MODULE_NAME}_icon_bg}]▌#[fg=#{E:@catppuccin_status_${MODULE_NAME}_text_fg}]#S"

source -q "${TMUX_PLUGINS_DIR}/*/utils/status_module.conf"
