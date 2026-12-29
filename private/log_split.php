#!/usr/bin/env php
<?php
if ($argc != 2 || $argv[1] == "-h") {
	printf("Usage: log_split.php path_to_log.txt\n");
	exit;
}
$logPath = $argv[1];
$dir = "/tmp/_out";
if (is_dir($dir)) {
    $files = new RecursiveIteratorIterator(new RecursiveDirectoryIterator($dir, RecursiveDirectoryIterator::SKIP_DOTS), RecursiveIteratorIterator::CHILD_FIRST);
    foreach ($files as $fileinfo) {
        $todo = ($fileinfo->isDir() ? 'rmdir' : 'unlink');
        $todo($fileinfo->getRealPath());
    }
    rmdir($dir);
}
mkdir($dir, 0755, true);
$in = fopen($logPath, "r");
$outMain = fopen("/tmp/_out/aall", "w");
$flag = false;
$outModule = null;
while (($line = fgets($in)) !== false) {
    if (str_starts_with($line, "Duration: ") && $outModule !== null) {
		fwrite($outModule, $line);
		fclose($outModule);
		$outModule = null;
		$flag = false;
	} else if (str_starts_with($line, "Install: ") && $outModule === null) {
		$matches = array();
		preg_match('/^Install\: ([^ ]*) .*/', $line, $matches);
		if (count($matches) < 2)
			continue;
		$outModule = fopen("/tmp/_out/" . $matches[1], "w");
		fwrite($outMain, $line);
		fwrite($outModule, $prevLine);
		fwrite($outModule, $line);
		$line = fgets($in);
		fwrite($outMain, $line);
		fwrite($outModule, $line);
		$flag = true;
	} else if ($flag == true) {
		fwrite($outModule, $line);
	} else
		fwrite($outMain, $line);
	$prevLine = $line;
}
fclose($outMain);
system("nemo /tmp/_out");
?>
