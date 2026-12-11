	# R148b: boot and retries must reach no modem operation while data is off.
	# shellcheck source=src/files/usr/lib/lw/common.sh
	if ( . /usr/lib/lw/common.sh; lw_data_off ); then
		proto_block_restart "$1"
		return 1
	fi
