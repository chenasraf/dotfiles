%hidden MODULE_NAME="online"

# NOTE online status
set -g @online_icon "ok"
set -g @offline_icon "nok"

set -gqF "@on_stat" "#{online_status}"

set -gqF "@catppuccin_${MODULE_NAME}_icon" "#{?#{==:#{@on_stat},ok},󰖩,󰖪}"
set -gqF "@catppuccin_${MODULE_NAME}_color" "#{E:@thm_mauve}"
# -F expands this now, before status_module.conf sets the colours, so their
# lookups are escaped to run at draw time instead.
set -gqF "@catppuccin_${MODULE_NAME}_text" "#[fg=##{E:@catppuccin_status_${MODULE_NAME}_icon_bg}]▌#[fg=##{E:@catppuccin_status_${MODULE_NAME}_text_fg}]#{?#{==:#{@on_stat},ok},on,off}"
# set -gqF "@catppuccin_${MODULE_NAME}_text" "#{online_status}"

source -q "${TMUX_PLUGINS_DIR}/*/utils/status_module.conf"
