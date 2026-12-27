-- True in easy mode (bin/easy): then nothing moves, to save battery.
local file = vim.env.HOME .. "/.local/state/rice/easy.conf"
return function() return vim.uv.fs_stat(file) ~= nil end
