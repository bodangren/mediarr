CREATE TABLE `OwnerInboxRead` (
	`activityEventId` integer PRIMARY KEY NOT NULL,
	`readAt` integer DEFAULT (strftime('%s','now')) NOT NULL
);
