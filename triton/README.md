# Moat on Triton

These modules configure Aalto endpoints in Triton:

1. moat-agents is a meta-module that specifies a recommended
   [moat-config.yaml](./configs/moat-config.yaml) that sets up
   easy to use moat environments. It loads modules for
   `moat` and `moat-harness-conf` as well.
2. moat loads the moat tool and sets the pre-downloaded image
   cache location.
3. moat-harness-conf loads the moat-harness-conf tool and sets up the
   [providers.json](./configs/providers.json) that describes
   where the providers can be found.
