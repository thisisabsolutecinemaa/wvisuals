-- wvisuals v1 | GLB downloader | Arceus X Neo
-- Downloads the repository's GLB source files into the executor filesystem.
-- NOTE: downloading GLB bytes does not import geometry into Roblox.

local BASE = "https://raw.githubusercontent.com/thisisabsolutecinemaa/wvisuals/main/"
local FILES = {
    "tung_tung_tung_sahur.glb",
    "worker-in-hazmat-suit.glb",
    "csgo_awp.glb",
    "ak47.glb",
}

if type(writefile) ~= "function" or type(readfile) ~= "function" then
    warn("[wvisuals loader] Executor must provide writefile and readfile.")
    return
end

local downloaded, failed = 0, {}
for _, filename in ipairs(FILES) do
    local ok, bytes = pcall(function()
        return game:HttpGet(BASE .. filename)
    end)
    if ok and type(bytes) == "string" and #bytes >= 12 and bytes:sub(1, 4) == "glTF" then
        local writeOK, writeErr = pcall(writefile, filename, bytes)
        if writeOK then
            local verifyOK, saved = pcall(readfile, filename)
            if verifyOK and type(saved) == "string" and #saved == #bytes and saved:sub(1,4) == "glTF" then
                downloaded = downloaded + 1
                print("[wvisuals loader] Installed: " .. filename .. " (" .. #saved .. " bytes)")
            else
                table.insert(failed, filename .. " (write verification failed)")
            end
        else
            table.insert(failed, filename .. " (write failed: " .. tostring(writeErr) .. ")")
        end
    else
        table.insert(failed, filename .. " (download/GLB validation failed)")
    end
end

print("[wvisuals loader] Finished: " .. downloaded .. "/" .. #FILES .. " files")
for _, message in ipairs(failed) do warn("[wvisuals loader] " .. message) end
print("[wvisuals loader] Files are stored in executor filesystem, not automatically imported into Workspace.")
