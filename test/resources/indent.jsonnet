local k = import 'k.libsonnet';
local utils = {
  labels(name):: { app: name, tier: 'backend' },
  container(name, image, port=8080):: {
    name: name,
    image: image,
    ports: [{ containerPort: port }],
    env: [
      { name: e.key, value: std.toString(e.value) }
      for e in std.objectKeysValues({ A: 1, B: 'x' })
    ],
  },
};
local deployment(name, replicas=1) = {
  apiVersion: 'apps/v1',
  kind: 'Deployment',
  metadata: { name: name, labels: utils.labels(name) },
  spec: {
    replicas: if replicas > 0 then replicas else error 'bad',
    selector: { matchLabels: utils.labels(name) },
    template: {
      metadata: { labels: utils.labels(name) },
      spec: {
        containers: [
          utils.container(name, 'repo/%s:%s' % [name, 'latest']),
        ],
      },
    },
  },
};
{
  [name + '.yaml']: deployment(name, replicas=2)
  for name in ['api', 'worker']
} + {
  config: {
    local cfg = self,
    a: 1,
    b: cfg.a + 2,
    c: function(x) x * cfg.b,
    assert self.a > 0 : 'a must be positive',
  },
  long:
    std.join(',', [
      'a',
      'b',
    ]),
  cond:
    if std.length(self.config) > 2 then
      'many'
    else
      'few',
}
