<?php
/**
 * Runs a full deployment with an installed target's real configuration. Only the parts that need
 * the host are replaced: GitHub's answer, the tool paths and the public address.
 * Run: php site-build.php INSTALLED_CONFIG URL
 */
declare(strict_types=1);
require __DIR__.'/../../scripts/o2switch/deploy.php';

class SiteDeployer extends HostingDeployer
{
    public function __construct(array $config, string $url)
    {
        parent::__construct($config);
        $this->config['url'] = $url; // The test Apache has no certificate; config validation requires https.
    }

    protected function head(): string
    {
        return trim($this->run(['git', '-C', $this->config['repository_path'], 'rev-parse', $this->config['branch'].'^{commit}'], true));
    }

    // branch-routing-test.php covers this gate.
    protected function approved(string $sha): bool
    {
        return true;
    }
}

umask(0027); // deploy.php's own entry point sets this.
$config = HostingDeployer::readJson($argv[1]);
// The host's path, never run for a static build. The controller puts its directory first on PATH,
// and this machine's /usr/bin would let a system Node shadow node_bin_dir.
$config['php_bin'] = '/opt/alt/php83/usr/bin/php';
$config['node_bin_dir'] = dirname(realpath(trim((string) shell_exec('command -v node'))));
(new SiteDeployer($config, $argv[2]))->command('deploy');
