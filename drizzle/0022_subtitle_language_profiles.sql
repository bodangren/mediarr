CREATE TABLE `SubtitleLanguageProfile` (
	`id` integer PRIMARY KEY AUTOINCREMENT NOT NULL,
	`name` text NOT NULL,
	`languages` text NOT NULL,
	`cutoff` integer,
	`upgradeAllowed` integer DEFAULT true NOT NULL,
	`added` integer DEFAULT (strftime('%s','now')) NOT NULL
);
--> statement-breakpoint
CREATE UNIQUE INDEX `SubtitleLanguageProfile_name_key` ON `SubtitleLanguageProfile` (`name`);
