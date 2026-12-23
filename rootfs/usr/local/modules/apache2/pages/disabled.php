<?php
$module = $_GET["m"] ?? "";
if (!preg_match("/^[0-9a-z_]+$/", $module))
	$module = "";
?><html>
<body>
The app "<?=htmlspecialchars($module);?>" has been disabled. Contact the administrator.
<?php
if (isset($_GET["torrent"]))
	echo "<br><br>Torrent apps are disabled. An administrator can change it in Settings.";
?>
</body>
</html>
