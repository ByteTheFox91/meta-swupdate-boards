--[[
    emmcsetup.lua - SWUpdate Lua handler for Raspberry Pi 4 A/B partition switching

    This handler determines which partition (copy1 or copy2) to install to,
    based on the currently booted partition. It ensures the update is always
    written to the inactive slot.

    U-Boot environment variables used:
        rpipart  - current boot partition number (2 or 3)
        ustate   - update state: 0=normal, 1=update pending confirmation

    Partition mapping:
        copy1 -> /dev/mmcblk0p2 (slot A)
        copy2 -> /dev/mmcblk0p3 (slot B)
--]]

local swupdate = require("swupdate")

function get_current_partition()
    -- Read the current boot partition from U-Boot environment
    local handle = io.popen("fw_printenv -n rpipart 2>/dev/null")
    if not handle then
        swupdate.info("Cannot read fw_printenv, defaulting to partition 2")
        return 2
    end

    local result = handle:read("*l")
    handle:close()

    local part = tonumber(result)
    if part == 2 or part == 3 then
        return part
    end

    swupdate.info("Invalid rpipart value: " .. tostring(result) .. ", defaulting to 2")
    return 2
end

function get_inactive_selection()
    local current = get_current_partition()
    if current == 2 then
        swupdate.info("Currently booted from partition 2 (slot A), will install to partition 3 (slot B)")
        return "copy2"
    else
        swupdate.info("Currently booted from partition 3 (slot B), will install to partition 2 (slot A)")
        return "copy1"
    end
end

-- This function is called by SWUpdate to determine which installation set to use
-- when multiple sets (copy1, copy2) are defined in sw-description
function swupdate_handlers.select_install_set()
    return get_inactive_selection()
end

-- Pre-install hook: verify we are not writing to the active partition
function preinst_handler(image)
    local current = get_current_partition()
    local target_device = image:get("device")

    if target_device == "/dev/mmcblk0p" .. tostring(current) then
        swupdate.error("ABORT: Attempting to write to the currently booted partition!")
        return 1
    end

    swupdate.info("Pre-install check passed: writing to " .. target_device)
    return 0
end

-- Post-install hook: mark update state and optionally verify written data
function postinst_handler(image)
    local inactive = get_inactive_selection()
    local target_part

    if inactive == "copy1" then
        target_part = "2"
    else
        target_part = "3"
    end

    -- Set U-Boot env to boot from the newly written partition
    local ret = os.execute("fw_setenv rpipart " .. target_part)
    if ret ~= 0 then
        swupdate.error("Failed to set rpipart in U-Boot environment")
        return 1
    end

    -- Mark update state as pending (1 = waiting for confirmation after reboot)
    ret = os.execute("fw_setenv ustate 1")
    if ret ~= 0 then
        swupdate.error("Failed to set ustate in U-Boot environment")
        return 1
    end

    -- Optionally set a boot attempt counter for rollback support
    ret = os.execute("fw_setenv boot_attempts 3")
    if ret ~= 0 then
        swupdate.warn("Failed to set boot_attempts, rollback may not work")
    end

    swupdate.info("Post-install: set rpipart=" .. target_part .. ", ustate=1")
    return 0
end

-- Register handlers if using custom handler types in sw-description
-- Uncomment below if sw-description uses: type = "emmcsetup_preinst" / "emmcsetup_postinst"
--
-- swupdate.register_handler("emmcsetup_preinst", preinst_handler, swupdate.HANDLER_MASK.PRE_INSTALL)
-- swupdate.register_handler("emmcsetup_postinst", postinst_handler, swupdate.HANDLER_MASK.POST_INSTALL)
