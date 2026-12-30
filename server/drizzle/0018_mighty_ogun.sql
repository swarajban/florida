CREATE TABLE "widget_quotes" (
	"id" integer PRIMARY KEY GENERATED ALWAYS AS IDENTITY (sequence name "widget_quotes_id_seq" INCREMENT BY 1 MINVALUE 1 MAXVALUE 2147483647 START WITH 1 CACHE 1),
	"text" text NOT NULL,
	"author" text NOT NULL,
	"updated_at" timestamp with time zone NOT NULL,
	"deleted_at" timestamp with time zone
);
--> statement-breakpoint
CREATE UNIQUE INDEX "widget_quotes_live_text_author_idx" ON "widget_quotes" USING btree ("text","author") WHERE "widget_quotes"."deleted_at" is null;
--> statement-breakpoint
INSERT INTO "widget_quotes" ("text", "author", "updated_at") VALUES
	('If something is permitted by the laws of physics, then the only thing that can prevent it from being technologically possible is not knowing how.', 'David Deutsch', statement_timestamp()),
	('What I cannot create, I do not understand.', 'Richard Feynman', statement_timestamp()),
	('The only way of discovering the limits of the possible is to venture a little way past them into the impossible.', 'Arthur C. Clarke', statement_timestamp()),
	('We can only see a short distance ahead, but we can see plenty there that needs to be done.', 'Alan Turing', statement_timestamp()),
	('The best way to predict the future is to invent it.', 'Alan Kay', statement_timestamp()),
	('Everything around you that you call life was made up by people that were no smarter than you.', 'Steve Jobs', statement_timestamp()),
	('The important thing is not to stop questioning.', 'Albert Einstein', statement_timestamp());
