from sqlalchemy import BigInteger, Boolean, Column, Date, ForeignKey, Integer, String, Text, DateTime, JSON, Float
from sqlalchemy.orm import relationship
from sqlalchemy.sql import func
from database import Base

class User(Base):
    __tablename__ = "users"
    
    id = Column(Integer, primary_key=True, index=True)
    email = Column(String, unique=True, index=True, nullable=False)
    name = Column(String, nullable=False)
    hashed_password = Column(String, nullable=False)
    is_active = Column(Boolean, default=True)
    # Profile (added after the first release; see _migrate_users in main.py)
    phone = Column(String, nullable=True)
    dob = Column(Date, nullable=True)
    bio = Column(String, nullable=True)
    avatar = Column(Text, nullable=True)  # base64 JPEG, resized by the app
    created_at = Column(DateTime(timezone=True), server_default=func.now())
    updated_at = Column(DateTime(timezone=True), onupdate=func.now())
    
    # Relationships
    favorites = relationship("UserFavorite", back_populates="user")
    installed_widgets = relationship("InstalledWidget", back_populates="user")

class WidgetListing(Base):
    __tablename__ = "widget_listings"
    
    id = Column(Integer, primary_key=True, index=True)
    name = Column(String, nullable=False, index=True)
    description = Column(Text, nullable=False)
    category = Column(String, index=True)  # e.g., "productivity", "entertainment", "health"
    author = Column(String, nullable=False)
    version = Column(String, default="1.0.0")
    price = Column(Float, default=0.0)  # 0 for free widgets
    config_schema = Column(JSON, nullable=False)  # JSON schema for widget configuration
    preview_image_url = Column(String)
    download_count = Column(Integer, default=0)
    rating = Column(Float, default=0.0)
    review_count = Column(Integer, default=0)
    is_featured = Column(Boolean, default=False)
    is_approved = Column(Boolean, default=True)
    created_at = Column(DateTime(timezone=True), server_default=func.now())
    updated_at = Column(DateTime(timezone=True), onupdate=func.now())
    
    # Relationships
    favorites = relationship("UserFavorite", back_populates="listing")
    installed_instances = relationship("InstalledWidget", back_populates="listing")

class UserFavorite(Base):
    __tablename__ = "user_favorites"
    
    id = Column(Integer, primary_key=True, index=True)
    user_id = Column(Integer, ForeignKey("users.id"), nullable=False)
    listing_id = Column(Integer, ForeignKey("widget_listings.id"), nullable=False)
    created_at = Column(DateTime(timezone=True), server_default=func.now())
    
    # Relationships
    user = relationship("User", back_populates="favorites")
    listing = relationship("WidgetListing", back_populates="favorites")

class InstalledWidget(Base):
    __tablename__ = "installed_widgets"
    
    id = Column(String, primary_key=True, index=True)  # UUID from Flutter app
    user_id = Column(Integer, ForeignKey("users.id"), nullable=False)
    listing_id = Column(Integer, ForeignKey("widget_listings.id"), nullable=False)
    name = Column(String, nullable=False)
    config = Column(JSON, nullable=False)  # User's custom configuration
    is_enabled = Column(Boolean, default=True)
    placement = Column(String)  # "homescreen", "overlay", "lock_screen"
    last_used = Column(DateTime(timezone=True))
    created_at = Column(DateTime(timezone=True), server_default=func.now())
    updated_at = Column(DateTime(timezone=True), onupdate=func.now())
    
    # Relationships
    user = relationship("User", back_populates="installed_widgets")
    listing = relationship("WidgetListing", back_populates="installed_instances")
    usage_stats = relationship("WidgetUsage", back_populates="widget")

class WidgetUsage(Base):
    __tablename__ = "widget_usage"
    
    id = Column(Integer, primary_key=True, index=True)
    widget_id = Column(String, ForeignKey("installed_widgets.id"), nullable=False)
    timestamp = Column(DateTime(timezone=True), server_default=func.now())
    event_type = Column(String)  # "open", "interact", "customize"
    duration_seconds = Column(Integer, nullable=True)
    data = Column(JSON, nullable=True)  # Additional event data
    
    # Relationships
    widget = relationship("InstalledWidget", back_populates="usage_stats")


# ---------------------------------------------------------------------------
# Per-user mirror of the data stored in the app's local SQLite database.
# IDs are the app's own string IDs; the primary key is (user_id, id) so two
# users can never see or overwrite each other's rows. Timestamps are the app's
# epoch-millisecond integers, stored as-is so they round-trip exactly.
# ---------------------------------------------------------------------------

class SyncNotebook(Base):
    __tablename__ = "sync_notebooks"

    user_id = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    id = Column(String, primary_key=True)
    name = Column(String, nullable=False)
    color = Column(BigInteger, nullable=False)
    icon_key = Column(String, nullable=False)
    theme = Column(String, nullable=False, server_default="clean_light")
    texture = Column(String, nullable=False, server_default="plain")
    cover_type = Column(String, nullable=False, server_default="none")
    cover_ref = Column(Text, nullable=True)
    created_at = Column(BigInteger, nullable=False)
    # updated_at is the app's own edit time (decides who wins a conflict).
    # server_ts is when the server stored it (what pull cursors compare), so a
    # device with a wrong clock can never hide changes from other devices.
    updated_at = Column(BigInteger, nullable=False, server_default="0")
    server_ts = Column(BigInteger, nullable=False, server_default="0", index=True)

class SyncNote(Base):
    __tablename__ = "sync_notes"

    user_id = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    id = Column(String, primary_key=True)
    notebook_id = Column(String, nullable=False, index=True)
    title = Column(String, nullable=False)
    content = Column(Text, nullable=False)
    raw_text = Column(Text, nullable=False)
    summary = Column(Text, nullable=True)
    source_app = Column(String, nullable=True)
    captured_via = Column(String, nullable=False, server_default="share")
    session_id = Column(String, nullable=True)
    content_hash = Column(String, nullable=True)
    summary_status = Column(String, nullable=False, server_default="done")
    included_in_notes = Column(Boolean, nullable=False, server_default="true")
    copied_at = Column(BigInteger, nullable=True)
    created_at = Column(BigInteger, nullable=False)
    updated_at = Column(BigInteger, nullable=False, server_default="0")
    server_ts = Column(BigInteger, nullable=False, server_default="0", index=True)

class SyncWidget(Base):
    __tablename__ = "sync_widgets"

    user_id = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    id = Column(String, primary_key=True)
    type = Column(String, nullable=False)
    name = Column(String, nullable=False)
    config = Column(JSON, nullable=False)
    placement = Column(String, nullable=False)
    enabled = Column(Boolean, nullable=False, default=True)
    source_listing_id = Column(String, nullable=True)
    created_at = Column(BigInteger, nullable=False)
    updated_at = Column(BigInteger, nullable=False)
    server_ts = Column(BigInteger, nullable=False, server_default="0", index=True)


class SyncDoc(Base):
    """The editable Notes page of a notebook (one markdown document)."""
    __tablename__ = "sync_docs"

    user_id = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    notebook_id = Column(String, primary_key=True)
    body = Column(Text, nullable=False)
    tidied_through = Column(BigInteger, nullable=False, server_default="0")
    updated_at = Column(BigInteger, nullable=False)
    server_ts = Column(BigInteger, nullable=False, server_default="0", index=True)


class SyncTombstone(Base):
    """Records that a row was deleted, so other devices delete it too."""
    __tablename__ = "sync_tombstones"

    user_id = Column(Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    kind = Column(String, primary_key=True)  # notebook | note | widget
    id = Column(String, primary_key=True)
    deleted_at = Column(BigInteger, nullable=False)
    server_ts = Column(BigInteger, nullable=False, server_default="0", index=True)
