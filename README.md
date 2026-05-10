
# *GUDS* - gtnh-update-daily-script

Simple bash script to automatically update a GTNH server instance with the latest (or a specified) daily run.

Requires:
* Github CLI (`gh`)
* `jq`
* `rsync`

***!!!*** Please back up your server files manually before using the script.

***!*** Please review the script fully before using it, ensure you understand what it's doing and that it is compatible with your server's directory structure.

***!*** Uses `sudo chown` to give ownership of new server files to the user.

