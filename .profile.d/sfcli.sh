# Heroku sources this at dyno start. Put the pinned Salesforce CLI from
# sfcli/ (installed by heroku-postbuild) ahead of any other sf on PATH.
export PATH="$HOME/sfcli/node_modules/.bin:$PATH"
