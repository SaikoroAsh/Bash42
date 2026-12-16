# Bash 42
*Warning : you should know your commands and how they work before using this project.*
## Usage

Bash 42 only works in Bash for now, zsh is not supported.

If this is your first download, run this:

```sh
curl -LO https://github.com/SaikoroAsh/Bash42/releases/latest/download/Bash42.zip && unzip Bash42.zip -d ~ && echo ". ~/.Bash42/bash42.sh" >> ~/.bashrc && source ~/.bashrc
```
After your first download, you can run this command to update to the last version:

`b42`

## Contribute
To contribute, you can submit your changes, and the project contributors will check the pull requests daily to accept or reject them.

## FAQ
### How to update automatically ?
In your **.bashrc** file, add `b42` on the start of a new line after `. ~/.bash42` so it will run the update command on the start of the shell.

```sh
echo "b42" >> ~/.bashrc
```
### You don't know where to start ?
Run the `help42` command to see all that is available.
