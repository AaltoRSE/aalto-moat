-- -*- lua -*-

whatis([[Name    : moat-harness-conf]])
whatis([[Version : 0.3.0]])
whatis([[Short description: Small command line tool for configuring harnesses for moat usage.]])
help([[Name    : moat-harness-conf]])
help([[Version : 0.3.0]])
help([[Small command line tool for configuring harnesses for moat usage.]])
help([[For more information: https://github.com/AaltoRSE/moat-harness-conf]])

local user=os.getenv("USER")

setenv("MOAT_HARNESS_CONF_PROVIDERS", "/appl/manual_installations/software/moat-harness-conf/providers.json")
setenv("MOAT_HARNESS_CONF_HOME_BASE", "/scratch/work/" .. user .. "/agents-home")
prepend_path("PATH", "/appl/manual_installations/software/moat-harness-conf/0.3.0")
