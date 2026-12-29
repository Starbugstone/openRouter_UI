<?php
declare(strict_types=1);

/**
 * The only place that ties a target to its branch, host and paths. Every path contains the
 * target name, so the two installations share no checkout, token, lock, state or release.
 */
function aiPlaygroundTarget(string $target, string $home, string $php): array
{
    [$branch, $host] = match ($target) {
        'preprod' => ['develop', 'preprod.aiplayground.starbugstone.com'],
        'production' => ['main', 'aiplayground.starbugstone.com'],
        default => throw new InvalidArgumentException('Choose preprod or production.'),
    };
    $name = "aiplayground-$target";
    $root = "$home/apps/$name";
    return [
        'root' => $root,
        // Separate checkouts keep one poller's fetch from changing the other's FETCH_HEAD.
        'repository_path' => "$home/repositories/$name",
        'github_repository' => 'Starbugstone/openRouter_UI',
        'branch' => $branch,
        'workflow' => 'ci.yml',
        'token_file' => "$root/shared/github-token",
        'php_bin' => $php,
        'composer_bin' => '/usr/local/bin/composer', // Unused by vite-static.
        'node_bin_dir' => '/opt/alt/alt-nodejs24/root/usr/bin',
        'url' => "https://$host",
        'keep_releases' => 3,
        'profile' => 'vite-static',
        'frontend_dir' => '.',
        'frontend_output' => 'dist',
        'health_mode' => 'static',
    ];
}
