CREATE TABLE `Tag` (
	`id` integer PRIMARY KEY AUTOINCREMENT NOT NULL,
	`label` text NOT NULL,
	`color` text DEFAULT '#808080' NOT NULL
);
--> statement-breakpoint
CREATE UNIQUE INDEX `Tag_label_key` ON `Tag` (`label`);
--> statement-breakpoint
CREATE TABLE `TagAssignment` (
	`id` integer PRIMARY KEY AUTOINCREMENT NOT NULL,
	`tagId` integer NOT NULL,
	`targetType` text NOT NULL,
	`targetId` integer NOT NULL
);
--> statement-breakpoint
CREATE UNIQUE INDEX `TagAssignment_tag_target_key` ON `TagAssignment` (`tagId`, `targetType`, `targetId`);
